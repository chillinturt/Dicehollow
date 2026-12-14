class_name CombatEngine
extends EngineBase
## Turn flow, action lists and resolution of weapons, spells and class features.

const CANNON_TYPES := ["flamethrower", "force_ballista", "protector"]
## Effects that end when the target takes damage (charms end when the caster's side harms the target).
const END_ON_DAMAGE_SPELLS := ["sleep", "hypnotic_pattern", "charm_person", "charm_monster", "animal_friendship", "suggestion"]
## Spells whose effects are a disease (Divine Health makes a paladin immune; Lay on Hands can cure them).
const DISEASE_SPELLS := ["contagion"]
## Healing spells that "have no effect on undead or constructs".
const NO_UNDEAD_HEALING := ["cure_wounds", "healing_word", "mass_cure_wounds", "mass_healing_word", "prayer_of_healing", "mass_heal"]
## The words a Command spell can give.
const COMMAND_WORDS := ["approach", "drop", "flee", "grovel", "halt"]
## Counterspell's choice "read the scroll" (fix_pick values are slot levels otherwise).
const SCROLL_PICK := 100

## Set by the session while it runs a request from a player who is playing the actor themselves.
## Only then does a weapon hit stop to ask about choices made after a hit (Divine Smite, Stunning
## Strike, maneuvers); the AI and tests use the pre-armed toggles instead.
var interactive := false
## The familiar delivering the touch spell being cast (execute sets it, _cast spends its reaction).
var _courier_id := ""
## True while the spell being cast reaches its target from the caster's Manifest Mind (Order of Scribes).
var _via_mind := false
## True while a spell is being cast from the druid's wildfire spirit (Enhanced Bond).
var _via_spirit := false

# ================================================================ turn flow

func current() -> Dictionary:
	if not s.in_combat or s.order.is_empty():
		return {}
	return C(s.order[clampi(s.turn, 0, s.order.size() - 1)])

func is_turn_of(c: Dictionary) -> bool:
	var cur = current()
	return not cur.is_empty() and cur.id == c.id

## Per-turn economy. Movement is derived, not stored: remaining = (speed + speed_bonus) x (1 + dashes) - moved,
## so a speed change mid-turn (Haste, grappled, Ray of Frost, Wild Shape) applies at once, as the rules say.
## "move" is a cached copy of move_left() for the UI.
func new_turn(c: Dictionary) -> Dictionary:
	return {"move": eff_speed(c), "moved": 0, "dashes": 0, "speed_bonus": 0, "speed_zero": false,
		"action": 1, "bonus": 1, "reaction": true, "attacks": 0, "attacked": false, "attacked_any": false,
		"cast_bonus": false, "cast_leveled_action": false, "once": {}, "disengaged": false, "melee_targets": [],
		"killed": false, "crit": false, "cantrip": false, "surged": false, "flurry": false, "haste_action": 0}

## Start a fight. `surprised`: ids of the creatures caught unaware (PHB p.189): each loses its first turn and
## can't take reactions until that turn is over. `only`: the creatures in this fight (Adventure mode: those
## who know about it); everyone else stays out of the initiative order until they join (Session._join_initiative).
func start_combat(surprised: Array = [], only: Array = []) -> void:
	if s.in_combat:
		return
	for c in all_combatants():
		c.erase("surprised")
		c.erase("ambush_marked")
	# In a fight of some creatures only, so are their summons, familiars and mounts.
	var takes_part := func(c: Dictionary) -> bool:
		return only.is_empty() or str(c.id) in only or str(c.get("summoner", "")) in only or str(c.get("rider", "")) in only
	s.fight_only = not only.is_empty()
	var caught: PackedStringArray = []
	for id in surprised:
		var sc: Dictionary = C(str(id))
		# Storm Rune (Rune Knight), known: the knight can't be surprised while it isn't incapacitated.
		if not sc.is_empty() and "storm" in Rules.runes_known(sc.get("features", {}), sc.get("choices", {})) and not is_incapacitated(sc):
			log_line("%s's Storm Rune foretells the ambush: not surprised." % nm(sc))
			continue
		if not sc.is_empty() and sc.get("tags", {}).has("no_surprise") and not is_incapacitated(sc):
			log_line("%s can't be surprised (Ioun Stone of Awareness)." % nm(sc))
			continue
		if not sc.is_empty() and alive(sc):
			sc.surprised = true
			caught.append(nm(sc))
	# A fight breaks a short rest (only light activity). A long rest survives less than an hour of fighting
	# (PHB p.186), so its window stays open for the DM to finish afterwards.
	if str(resting().get("kind", "")) == "short":
		s.resting = {}
		log_line("[color=#ff9c8f]The fight interrupts the short rest: no benefit from it.[/color]")
	# Arcane Recovery has to be used right after the short rest, not in the middle of a fight.
	# The same goes for spending hit dice.
	for c in all_combatants():
		c.erase("arcane_budget")
		c.erase("nature_budget")
		c.erase("hd_window")
		# Arrows from the last fight that nobody went back for are left behind.
		c.erase("ammo_recover")
		c.erase("ammo_spent")
		# Avenging Angel: each creature faces the aura of menace once per battle.
		for e in c.effects:
			if e.get("tag", "") == "avenging_angel":
				e.menaced = {}
	# Battle Smith defenders join automatically.
	for c in all_combatants():
		if alive(c) and takes_part.call(c) and c.features.has("steel_defender") and not _has_summon(c, "Steel Defender"):
			var d = CombatantFactory.steel_defender(new_id("s"), c)
			d.pos = _free_cell_near(c.pos)
			s.combatants[d.id] = d
	# Beast Master companions too.
	for c in all_combatants():
		if alive(c) and takes_part.call(c) and c.get("kind", "") == "pc":
			ensure_beast_companion(c)
		# Legion of One (Echo Knight 18th): rolling initiative with no Unleash Incarnation left gives one back.
		if alive(c) and takes_part.call(c) and c.get("features", {}).has("legion_of_one") and c.get("resources", {}).has("unleash_incarnation") and res_left(c, "unleash_incarnation") <= 0:
			c.resources.unleash_incarnation.cur = 1
			log_line("%s regains a use of Unleash Incarnation (Legion of One)." % nm(c))
	var order: Array = []
	for c in all_combatants():
		if not alive(c):
			continue
		c.turn = new_turn(c)
		c.acted = false
		c.erase("turn_round")
		c.erase("skip_round")
		if not takes_part.call(c):
			continue
		# Relentless Rage's DC only resets on a short or long rest (see the rest functions).
		# Summons act right after their summoner, except those that roll for themselves (a familiar). A
		# controlled mount has no turn of its own: it moves on its rider's.
		if (c.kind == "summon" and not c.get("own_init", false)) or is_controlled_mount(c):
			continue
		# Ambush Master (Scout 13th): advantage on initiative.
		var adv = 1 if c.get("init_adv", false) or c.get("features", {}).has("ambush_master") else 0
		# Vigilant Blessing (Twilight Domain): advantage on the next initiative roll, then it's spent.
		if has_tag(c, "vigilant_blessing"):
			adv = 1
			remove_effects_where(c, func(e): return e.get("tag", "") == "vigilant_blessing")
		# Inspiration: initiative is a Dexterity check.
		if spend_inspiration(c, "initiative roll"):
			adv = 1
		var r = Dice.roll_d20(adv, c.tags.has("halfling_lucky"))
		var bonus: int = int(c.init_bonus) + int(mod_sum(c, "initiative"))
		if init_defer and guidance_offer(c):
			s.init_offers = s.get("init_offers", []) + [str(c.id)]   # asked once the order is set (see init_defer)
		else:
			bonus += guidance_bonus(c, "%s rolled %d for initiative." % [c.name, int(r.roll) + bonus])
		for e in c.effects:
			if e.get("tag", "") == "gift_of_alacrity":
				bonus += Dice.d(8)
		c.init = int(r.roll) + bonus
		c.init_tiebreak = int(c.mods.get("dex", 0)) * 100 + Dice.d(99)
		order.append(c)
		dice_event(c.id, "Initiative", d20_faces(r), bonus, c.init, "", "", "init")
		log_line("%s rolls initiative: %d%s %s = [b]%d[/b]" % [nm(c), r.roll, " (adv)" if adv > 0 else "", Rules.fmt_mod(bonus), c.init])
	order.sort_custom(func(a, b): return [a.init, a.init_tiebreak] > [b.init, b.init_tiebreak])
	var ids: Array = []
	for c in order:
		ids.append(c.id)
		for o in all_combatants():
			if o.kind == "summon" and o.summoner == c.id and alive(o) and not o.get("own_init", false) and not is_controlled_mount(o) and not o.get("echo", false):
				o.init = c.init
				ids.append(o.id)
	# A summon whose summoner isn't in the fight (its rider's borrowed Phantom Steed, say) goes last.
	for o in all_combatants():
		if o.kind == "summon" and alive(o) and takes_part.call(o) and not o.id in ids and not o.get("own_init", false) and not is_controlled_mount(o) and not o.get("echo", false):
			ids.append(o.id)
	s.order = ids
	s.turn = 0
	s.round = 1
	s.in_combat = true
	# Thief's Reflexes: a second turn this first round, unless the thief was surprised.
	for c in order:
		if c.get("features", {}).has("thiefs_reflexes") and not c.get("surprised", false):
			c.reflex_turn = true
	log_line("[color=#ffd166][b]⚔ Combat begins! Round 1[/b][/color]")
	if not caught.is_empty():
		log_line("[color=#ff9c8f]Surprised: %s. They lose their first turn and can't react until it ends.[/color]" % ", ".join(caught))
	sfx("combat_start")
	# Inspiring Leader.
	for c in all_combatants():
		if c.get("feats", []).has("inspiring_leader"):
			for o in allies_of(c):
				grant_temp_hp(o, c.level + maxi(0, int(c.mods.cha)), "Inspiring Leader")
	# Rolling initiative with nothing left: Superior Inspiration (bard 20th) 1 Bardic Inspiration, Perfect Self
	# (monk 20th) 4 ki, Relentless (Battle Master 15th) 1 superiority die, Tireless Spirit (Samurai 10th) 1 Fighting
	# Spirit. A diviner who hasn't foreseen the day yet rolls its Portent dice.
	for c in all_combatants():
		if not alive(c):
			continue
		for row in [["superior_inspiration", "bardic_inspiration", 1], ["perfect_self", "ki", 4], ["relentless", "superiority", 1], ["tireless_spirit", "fighting_spirit", 1]]:
			if c.features.has(row[0]) and c.resources.has(row[1]) and res_left(c, row[1]) == 0:
				c.resources[row[1]].cur = mini(int(row[2]), int(c.resources[row[1]].max))
				log_line("%s regains %d %s (%s)." % [nm(c), int(c.resources[row[1]].cur), c.resources[row[1]].name, Data.feature(row[0]).get("name", row[0])])
		if c.features.has("portent") and not c.has("portent"):
			roll_portent(c)
	if not s.order.is_empty():
		# A player still to say whether Guidance goes on their initiative: the first turn waits for the answers.
		if s.get("init_offers", []).is_empty():
			begin_turn(current())
		else:
			s.init_hold = true

func _has_summon(c: Dictionary, name: String) -> bool:
	for o in all_combatants():
		if o.get("summoner", "") == c.id and o.name == name and alive(o):
			return true
	return false

func _free_cell_near(p: Vector2i) -> Vector2i:
	for r in range(1, 6):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var q = p + Vector2i(dx, dy)
				if in_bounds(q) and not blocks_move(q) and creature_at(q).is_empty():
					return q
	return p

func end_combat() -> void:
	settle_pending_hit()
	s.in_combat = false
	s.erase("init_offers")
	s.erase("init_hold")
	s.erase("fight_only")
	CS.fight_over(self)   # armory chat 14: Kas wants blood; sentient items' grudges reset
	# A fight during a long rest counts toward each fighter's hour of strenuous activity (PHB p.186).
	if not resting().is_empty():
		var secs: int = maxi(1, int(s.get("round", 1))) * 6
		for cid in s.get("order", []):
			var f: Dictionary = C(str(cid))
			if f.is_empty() or not f.id in resting().get("who", []):
				continue
			if rest_spent(f.id) + secs >= REST_CAST_CAP:
				resting().who.erase(f.id)
				log_line("[color=#ff9c8f]%s has now spent an hour on strenuous activity: the rest is spoiled for them.[/color]" % nm(f))
			else:
				_rest_spend(f, secs, "fighting", "fight")
	s.order = []
	s.round = 0
	for c in all_combatants():
		c.turn = {}
		c.erase("surprised")
		end_wild_shape(c)
		# Combat-length effects (1 minute or less) end with the fight, conditions included.
		# Prone, grapples and other holds (which have no timer) end too.
		remove_effects_where(c, func(e): return int(e.get("rounds", 0)) <= 10 or e.get("cond", "") == "prone" or e.has("escape_dc"))
		_frenzy_check(c)
		c.hidden = false
		c.erase("hide_noticed")
		# Creatures kept in being by a concentration spell of a minute or less (Animate Objects) go when the
		# fight ends. An hour-long one (Summon Beast) stays for as long as the caster concentrates.
		if c.get("conc_summon", "") != "" and not c.dead \
				and int(Data.spell(str(c.conc_summon).get_slice(":", 1)).get("duration_rounds", 10)) <= 10:
			var csrc = C(str(c.conc_summon).get_slice(":", 0))
			if not csrc.is_empty():
				end_concentration(csrc, true)
			c.dead = true
		if c.kind == "summon" and c.get("cannon", "") != "":
			c.dead = true
		# An Echo Knight's echo fades when the fight is over.
		if c.get("echo", false):
			c.dead = true
			c.gone = true
		c.erase("extra_turn")
		c.erase("reflex_turn")
		remove_effects_where(c, func(e): return e.get("tag", "") == "strength_before_death")
	# Loose magic stones lose their magic with the fight, like other effects of a minute or less.
	s.items = ground_items().filter(func(it): return int(it.get("rounds", 0)) > 10)
	log_line("[color=#ffd166][b]Combat ends.[/b][/color]")
	# Half the ammunition shot can be gathered up again (PHB p.146).
	Inventory.combat_over(self)
	# Summons whose spell ran out with the fight's short effects (a fading Phantom Steed) leave now.
	_sweep_summons()
	purge_gone(true)

func begin_turn(c: Dictionary) -> void:
	c.turn = new_turn(c)
	c.erase("last_check")   # Use Guidance can't reach back past the end of a turn
	# Legendary actions come back at the start of its turn.
	if c.get("legendary", null) is Dictionary:
		c.legendary.left = int(c.legendary.get("max", 3))
	# Surprised: this first turn is lost (see _surprised_turn), and its reaction only comes back when the turn is over.
	var surprised: bool = c.get("surprised", false)
	if surprised:
		c.erase("surprised")
		c.turn.reaction = false
	# A serial per turn taken, so "not on the turn it was cast" checks work whatever the round.
	s.turn_serial = int(s.get("turn_serial", 0)) + 1
	c.turn.serial = s.turn_serial
	# Armory chat 25: the caster's Earthquake shakes the structures in its area again (Breakable.quake).
	for z in s.zones.duplicate():
		if str(z.get("spell", "")) == "earthquake" and str(z.get("src", "")) == str(c.id) and not z.get("hidden", false):
			var zc = z.get("center", null)
			var qw: Array = MapObjects.BRK.radius_walls(self, zc, int(z.get("area", {}).get("size", 100)), corner_area(z.get("area", {}))) if zc is Vector2i else []
			MapObjects.BRK.quake(self, c, z.get("cells", []) + qw, int(z.get("dc", 10)))
	c.acted = true
	c.turn_round = int(s.round)
	# A controlled mount takes its turn with its rider: fresh movement, action and reaction now.
	var steed: Dictionary = mount_of(c) if c.has("mount") else {}
	if not steed.is_empty() and is_controlled_mount(steed):
		steed.turn = new_turn(steed)
		steed.turn.serial = s.turn_serial
		steed.turn_round = int(s.round)
		c.pos = steed.pos
		# A controlled mount has no turn of its own: its surprise is over when its rider's turn comes.
		if not c.get("surprised", false):
			steed.erase("surprised")
	c.erase("displace_off")   # Cloak of Displacement works again from the start of the turn
	refresh_teams()
	log_line("[color=#c9a14a]— %s's turn (round %d) —[/color]" % [c.name, s.round])
	tick_effects(c.id, "start")
	_frenzy_check(c)
	_tick_zones(c)
	_tick_ropes(c.id)
	_tick_items(c.id)
	_tick_conjured()
	_check_thralls()
	_tick_damage(c, "start")
	WW.turn_start(self, c)
	WT.turn_start(self, c)
	Inventory.XG.turn_start(self, c)
	Inventory.TC.turn_start(self, c)
	Inventory.FN.turn_start(self, c)   # armory chat 17: the Devotee's Censer's incense
	WM.turn_start(self, c)   # armory chat 13: the Goat of Terror's aura
	WM.tick(self)
	MapObjects.DIG.tick(self)   # armory chat 26: Passwall closes, frozen water thaws
	MapObjects.BLD.tick(self)   # armory chat 27: Wall of Stone sets or crumbles, lean-tos fall apart
	# Armory chat 14: devoured inside a Bag of Devouring; an artifact's regeneration; berserk or item-charmed.
	if CS.bag_turn(self, c):
		return
	AF.turn_start(self, c)
	CS.turn_start(self, c)
	if not alive(c):
		return
	# Elder Champion (Oath of the Ancients 20th): 10 HP at the start of each of the paladin's turns.
	if has_tag(c, "elder_champion") and c.hp < eff_max_hp(c) and not c.get("death", {}).get("dead", false):
		heal_creature(c, 10, c, "Elder Champion")
	_beyond_death_lapse(c)
	# Searing Vengeance (Celestial 14th): instead of a death save, spring up with half HP in a burst of radiance.
	if c.kind == "pc" and c.hp <= 0 and not c.death.dead and res_left(c, "searing_vengeance") > 0:
		spend_res(c, "searing_vengeance")
		c.hp = eff_max_hp(c) / 2
		c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		remove_effects_where(c, func(e): return e.get("cond", "") == "prone")
		log_line("[color=#ffd166]%s rises in searing radiance (Searing Vengeance)![/color]" % nm(c))
		fx("burst", c.pos, c.pos, "#fff2a8", [], "holy")
		for o in enemies_of(c):
			if alive(o) and dist(o, c) <= 30:
				apply_damage(o, [{"amount": Dice.roll("2d8").total + maxi(0, int(c.mods.cha)), "type": "radiant"}], c, {"magic": true})
				if alive(o):
					add_effect(o, {"name": "Searing Vengeance", "cond": "blinded", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
	# Strength before Death: no death save on the samurai's extra turn.
	if c.kind == "pc" and c.hp <= 0 and not c.death.dead and not has_tag(c, "strength_before_death"):
		_death_save(c)
		# Rage Beyond Death: the zealot keeps acting at 0 hit points.
		if not beyond_death(c):
			return
	# Survivor (Champion 18th): at no more than half HP (but above 0), regain 5 + CON at the start of the turn.
	if c.features.has("survivor") and c.hp > 0 and c.hp <= eff_max_hp(c) / 2:
		heal_creature(c, 5 + int(c.mods.con), c, "Survivor")
	if c.tags.has("regeneration") and c.hp > 0 and c.hp < c.max_hp:
		var amt = int(c.tags.regeneration) if c.tags.regeneration is int else 10
		heal_creature(c, amt, c, "Regeneration")
	for name in c.recharge.keys():
		if not c.recharge[name]:
			var need = _recharge_need(c, name)
			var r = Dice.d(6)
			if r >= need:
				c.recharge[name] = true
				log_line("%s's %s recharges (%d)." % [nm(c), name, r])
	# Wild Magic Surge rows that act at the start of the sorcerer's turns: 5 HP a turn, and a new surge each turn
	# (a roll of 01-02 again counts as nothing).
	if has_tag(c, "surge_regen") and c.hp > 0:
		heal_creature(c, 5, c, "Wild Magic Surge")
	if has_tag(c, "surge_each_turn") and c.hp > 0:
		var sr: int = _surge_d100(c)
		if sr > 2:
			wild_magic_surge(c, sr, true)
		else:
			log_line("  The wild magic around %s flickers (%02d: no effect)." % [nm(c), sr])
	# Heroism temp HP.
	for e in c.effects:
		if e.get("tag", "") == "heroism":
			grant_temp_hp(c, int(e.get("value", 1)), "Heroism")
	# Zones and auras that hurt creatures starting their turn there.
	_zone_triggers(c)
	_aura_triggers(c, "start_turn")
	_draconic_presence_check(c)
	_hound_check()
	_event_horizon(c)
	_paladin_turn_start(c)
	_spores_check()
	_vessel_check()
	_halo_of_spores(c)
	# Guarded Mind (Psi Warrior 10th): charmed or frightened as its turn starts, the fighter spends a Psionic Energy
	# die to end every effect on it causing those conditions.
	if c.features.has("guarded_mind") and (has_cond(c, "charmed") or has_cond(c, "frightened")) and res_left(c, "psi_dice") > 0 and alive(c) and c.hp > 0:
		spend_res(c, "psi_dice")
		remove_effects_where(c, func(e): return e.get("cond", "") in ["charmed", "frightened"])
		log_line("%s clears their mind (Guarded Mind): no longer charmed or frightened." % nm(c))
	if not alive(c) or c.hp <= 0:
		return
	if c.features.has("dread_ambusher") and s.round == 1:
		c.turn.speed_bonus = 10
		c.turn.ambush = true
	# Aura of Alacrity (Oath of Glory 7th): an ally starting its turn within 5 ft (10 ft at 18th level) of the
	# paladin gets +10 ft walking speed until the end of the turn.
	for p in allies_of(c, false):
		if p.get("features", {}).has("aura_of_alacrity") and alive(p) and not is_incapacitated(p) \
				and dist(p, c) <= (10 if int(p.class_levels.get("paladin", 0)) >= 18 else 5):
			c.turn.speed_bonus = int(c.turn.get("speed_bonus", 0)) + 10
			log_line("  %s is quickened by %s's Aura of Alacrity (+10 ft)." % [nm(c), nm(p)])
			break
	if has_tag(c, "haste"):
		c.turn.haste_action = 1
	release_broken_grapples()
	sync_move(c)
	if surprised:
		_surprised_turn(c)
		return
	# Starry archer / spiritual weapon etc. are handled as bonus actions.
	if is_incapacitated(c):
		log_line("%s is incapacitated and can't act." % nm(c))
	else:
		_compelled_move(c)
		_start_turn_compulsions(c)
	_storm_stages(c)

## A surprised creature's first turn (PHB p.189): start-of-turn effects have happened, but it can't move or act,
## so the turn ends at once. Its reaction comes back as the turn ends.
func _surprised_turn(c: Dictionary) -> void:
	log_line("[color=#ff9c8f]%s is surprised: no move, action or bonus action this turn.[/color]" % nm(c))
	float_text(c.id, "Surprised!", "#ff9c8f")
	var serial: int = int(c.turn.get("serial", 0))
	end_turn()
	if c.get("turn", {}) is Dictionary and int(c.turn.get("serial", -1)) == serial:
		c.turn.reaction = true

## Who would be surprised if `sneakers` crept up (PHB p.189): each rolls Stealth once, and every creature hostile
## to any of them that notices none of them (each Stealth at least its passive Perception, -5 in dim light, or
## it can't see them at all in the dark) is surprised. The DM confirms the result before the fight starts.
## Returns {"rolls": {cid: Stealth total}, "surprised": [cids]}.
func surprise_check(sneakers: Array) -> Dictionary:
	var rolls := {}
	var sn: Array = []
	for id in sneakers:
		var c: Dictionary = C(str(id))
		if c.is_empty() or not conscious(c):
			continue
		rolls[c.id] = int(stealth_roll(c).total)
		sn.append(c)
	var out: Array = []
	for o in all_combatants():
		if o.id in rolls or not conscious(o) or is_controlled_mount(o):
			continue
		var threats: Array = sn.filter(func(c): return hostile(c, o))
		if threats.is_empty():
			continue
		var noticed := false
		for c in threats:
			if not Lighting.hidden_by_dark(self, o, c) and int(rolls[c.id]) < Lighting.passive_vs(self, o, c):
				noticed = true
				break
		if not noticed:
			out.append(o.id)
	return {"rolls": rolls, "surprised": out}

## Hand-set cover ends when the creature moves.
func _leave_cover(c: Dictionary) -> void:
	if c.has("cover"):
		c.erase("cover")

## Damage over time on `c` at the start or end of its turn (effect key "tick_damage"):
##   with "save": the creature saves first; success ends the spell, failure deals the damage
##     (Phantasmal Killer, Searing Smite's flames).
##   without: the damage just lands; "once" removes the effect afterwards (Melf's Acid Arrow).
func _tick_damage(c: Dictionary, when: String) -> void:
	for e in c.effects.duplicate():
		var td = e.get("tick_damage", null)
		if not td is Dictionary or str(td.get("when", "end")) != when or not e in c.effects or not alive(c):
			continue
		var src = C(e.get("src", ""))
		if td.has("save"):
			log_line("%s struggles against %s." % [nm(c), e.get("name", "an effect")])
			if saving_throw(c, str(td.save), int(e.get("dc", 10)), src, {"spell": true, "cond": e.get("cond", "")}):
				log_line("  %s is free of %s." % [nm(c), e.get("name", "")])
				c.effects.erase(e)
				# "On a success, the spell ends." (Weird: only for that creature, "spell_ends": false.)
				if td.get("spell_ends", true) and e.get("conc", false) and not src.is_empty() and src.conc.get("spell", "") == e.get("spell", ""):
					end_concentration(src, true)
				continue
		apply_damage(c, [{"amount": Dice.roll(str(td.dice)).total, "type": str(td.get("type", "force"))}], src, {"spell": true})
		if td.get("once", false):
			c.effects.erase(e)

## Compulsion: an affected creature spends its movement heading the way the caster chose
## (away from the caster unless a cell was picked) before it does anything else.
func _compelled_move(c: Dictionary) -> void:
	var ce = {}
	for e in c.effects:
		if e.get("tag", "") == "compelled":
			ce = e
	if ce.is_empty() or move_budget(c) <= 0:
		return
	var src = C(ce.get("src", ""))
	var toward = ce.get("toward", null)
	var anchor: Vector2 = Vector2(toward) if toward is Vector2i else (center_of(src) if not src.is_empty() else Vector2(c.pos))
	var away: bool = not toward is Vector2i
	var reach = reachable(c, move_budget(c))
	var best: Vector2i = c.pos
	var best_d: float = Vector2(c.pos).distance_to(anchor)
	for q in reach:
		if reach[q].get("occupied", false):
			continue
		var d: float = Vector2(q).distance_to(anchor)
		if (away and d > best_d + 0.01) or (not away and d < best_d - 0.01):
			best_d = d
			best = q
	if best != c.pos:
		log_line("%s is compelled to move." % nm(c))
		move(c, best)

## Spells that take over part of a creature's turn as it begins:
##   confused (Confusion): d10 — 1 wanders at random, 2-6 does nothing, 7-8 lashes out at a random
##     creature within reach, 9-10 acts normally. Either way it can't take reactions (mods.no_reactions).
##   crown_of_madness: it must spend its action attacking one of its own allies within reach, if any.
##   mind_whip (Tasha's Mind Whip): it gets only one of move, action or bonus action; here it keeps the action.
func _start_turn_compulsions(c: Dictionary) -> void:
	for e in c.effects.duplicate():
		if not e in c.effects or not alive(c) or c.hp <= 0:
			continue
		match str(e.get("tag", "")):
			"confused":
				var r: int = Dice.d(10)
				if r == 1:
					log_line("%s is confused and wanders off (%d)." % [nm(c), r])
					var reach = reachable(c, move_left(c))
					var cells: Array = reach.keys().filter(func(q): return not reach[q].get("occupied", false) and q != c.pos)
					if not cells.is_empty():
						move(c, cells[randi() % cells.size()])
					c.turn.action = 0
					c.turn.bonus = 0
					c.turn.speed_zero = true
				elif r <= 6:
					log_line("%s is confused and does nothing (%d)." % [nm(c), r])
					c.turn.action = 0
					c.turn.bonus = 0
					c.turn.speed_zero = true
				elif r <= 8:
					log_line("%s is confused and lashes out (%d)." % [nm(c), r])
					var atk = best_melee(c)
					var near: Array = all_combatants().filter(func(o): return alive(o) and o.id != c.id and not atk.is_empty() and dist(c, o) <= int(atk.get("reach", 5)))
					if not near.is_empty():
						_attack_with(c, near[randi() % near.size()], atk)
					c.turn.action = 0
					c.turn.bonus = 0
					c.turn.speed_zero = true
				else:
					log_line("%s shakes off the confusion for now (%d)." % [nm(c), r])
			"crown_of_madness":
				var atk2 = best_melee(c)
				var src = C(str(e.get("src", "")))
				var victim: Dictionary = {}
				for o in all_combatants():
					if alive(o) and o.id != c.id and o.hp > 0 and not src.is_empty() and o.id != src.id and hostile(src, o) and not atk2.is_empty() and dist(c, o) <= int(atk2.get("reach", 5)):
						victim = o
						break
				if not victim.is_empty():
					log_line("%s is driven to attack %s!" % [nm(c), nm(victim)])
					_attack_with(c, victim, atk2, {"opportunity": true})
					c.turn.action = 0
			"mind_whip":
				log_line("%s's mind reels: it can only take its action this turn." % nm(c))
				c.turn.bonus = 0
				c.turn.speed_zero = true
			"commanded":
				c.effects.erase(e)
				_obey_command(c, C(str(e.get("src", ""))), str(e.get("command", "grovel")))
			"turned":
				_turned_turn(c, C(str(e.get("src", ""))))
	sync_move(c)

## Command: the creature obeys the word on its turn, then the spell is spent.
func _obey_command(c: Dictionary, src: Dictionary, word: String) -> void:
	match word:
		"approach":
			# It moves straight toward the caster, and its turn ends if it gets within 5 ft.
			if not src.is_empty() and alive(src):
				_step_toward(c, src)
				if dist(c, src) <= 5:
					log_line("%s obeys the command to approach and ends its turn." % nm(c))
					_lose_turn(c)
				else:
					log_line("%s obeys the command to approach." % nm(c))
		"drop":
			log_line("%s obeys the command to drop what it is holding, and its turn ends." % nm(c))
			_lose_turn(c)
		"flee":
			log_line("%s obeys the command to flee." % nm(c))
			if not src.is_empty():
				_run_from(c, src, true)
			_lose_turn(c)
		"halt":
			log_line("%s obeys the command to halt: it doesn't move or act." % nm(c))
			_lose_turn(c)
		_:
			log_line("%s obeys the command to grovel: it falls prone and its turn ends." % nm(c))
			if not has_cond(c, "prone"):
				add_effect(c, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": c.id})
			_lose_turn(c)

## Turned: the creature spends its turn getting as far from the turner as it can. It Dashes, or
## tries to break a hold that keeps it in place, and if it has nowhere to go it takes the Dodge action.
func _turned_turn(c: Dictionary, src: Dictionary) -> void:
	if src.is_empty():
		_lose_turn(c)
		return
	var hold: Dictionary = escape_effect(c)
	if move_left(c) <= 0 and not hold.is_empty():
		log_line("%s is turned and struggles to get away." % nm(c))
		_basic(c, {"id": "escape", "cost": "action"}, [])
		if escape_effect(c).is_empty() and alive(c):
			_run_from(c, src, false)
	elif _run_from(c, src, true):
		log_line("%s flees from %s." % [nm(c), nm(src)])
	else:
		log_line("%s is turned but has nowhere to run, so it cowers (Dodge)." % nm(c))
		add_effect(c, {"name": "Dodging", "tag": "dodge", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	_lose_turn(c)

## Move `c` as far from `from` as its movement allows. With `dash`, once it has moved it takes the
## Dash action and keeps going. Returns true if it moved at all.
func _run_from(c: Dictionary, from: Dictionary, dash: bool) -> bool:
	var moved := false
	for leg in (2 if dash else 1):
		if leg == 1:
			if not moved or not s.in_combat or int(c.turn.get("action", 0)) <= 0 or not alive(c) or c.hp <= 0:
				break
			pay(c, "action")
			c.turn.dashes = int(c.turn.get("dashes", 0)) + 1
			sync_move(c)
		var budget: int = move_left(c) if s.in_combat else eff_speed(c)
		if budget <= 0:
			break
		var reach = reachable(c, budget)
		var best: Vector2i = c.pos
		var best_d: int = _dist_from(c, c.pos, from)
		for q in reach:
			if reach[q].get("occupied", false):
				continue
			var d: int = _dist_from(c, q, from)
			if d > best_d:
				best_d = d
				best = q
		if best == c.pos:
			break
		move(c, best)
		moved = true
	return moved

## Move `c` along the most direct route toward `to`, as far as its movement allows.
func _step_toward(c: Dictionary, to: Dictionary) -> void:
	var budget: int = move_left(c) if s.in_combat else eff_speed(c)
	if budget <= 0:
		return
	var reach = reachable(c, budget)
	var best: Vector2i = c.pos
	var best_d: int = dist(c, to)
	for q in reach:
		if reach[q].get("occupied", false):
			continue
		var d: int = _dist_from(c, q, to)
		if d < best_d:
			best_d = d
			best = q
	if best != c.pos:
		move(c, best)

## The creature's turn is spent: no action, bonus action or further movement.
func _lose_turn(c: Dictionary) -> void:
	c.turn.action = 0
	c.turn.bonus = 0
	c.turn.haste_action = 0
	c.turn.speed_zero = true

## Storm of Vengeance: each round (on the caster's turn) the storm does something new over its area.
func _storm_stages(c: Dictionary) -> void:
	for z in s.zones.duplicate():
		if z.get("src", "") != c.id or not z.data.get("storm", false):
			continue
		z.stage = int(z.get("stage", 1)) + 1
		var inside: Array = creatures_in_cells(z.cells, c.id)
		match int(z.stage):
			2:
				log_line("Acidic rain falls from the storm.")
				for o in inside:
					apply_damage(o, [{"amount": Dice.roll("1d6").total, "type": "acid"}], c, {"spell": true})
			3:
				log_line("Six bolts of lightning lance down from the storm.")
				var foes: Array = inside.filter(func(o): return hostile(c, o)).slice(0, 6)
				for o in foes:
					fx("bolt", o.pos, o.pos, "#9fd0ff", [], "lightning")
					var ok = saving_throw(o, "dex", int(z.dc), c, {"spell": true})
					var amt: int = Dice.roll("10d6").total
					apply_damage(o, [{"amount": amt / 2 if ok else amt, "type": "lightning"}], c, {"spell": true})
			4:
				log_line("Hailstones pound everything under the storm.")
				for o in inside:
					apply_damage(o, [{"amount": Dice.roll("2d6").total, "type": "bludgeoning"}], c, {"spell": true})
			5:
				log_line("Gusts and freezing rain lash the area: it becomes difficult terrain and heavily obscured.")
				z.data = z.data.duplicate(true)
				z.data.difficult = true
				z.data.obscure = "storm"

## Count down the zones `c` created; they vanish when the spell's duration runs out
## (and a concentration zone takes the concentration with it).
func _tick_zones(c: Dictionary) -> void:
	for z in s.zones.duplicate():
		if z.get("src", "") != c.id or int(z.get("rounds", 0)) <= 0:
			continue
		z.rounds = int(z.rounds) - 1
		if z.rounds <= 0:
			s.zones.erase(z)
			log_line("%s fades away." % z.name)
			if z.get("conc", false) and c.conc.get("spell", "") == z.spell:
				end_concentration(c, true)

## Count down loose items whose magic comes from `cid` (magic stones on the ground last as long as the spell).
func _tick_items(cid: String) -> void:
	for it in ground_items().duplicate():
		if str(it.get("src", "")) != cid:
			continue
		it.rounds = int(it.get("rounds", 1)) - 1
		if it.rounds <= 0:
			ground_items().erase(it)
			log_line("A magic stone on the ground loses its glow.")

func _recharge_need(c: Dictionary, name: String) -> int:
	for a in c.attacks + c.mactions:
		if a.get("name", "") == name:
			return maxi(2, int(a.get("recharge", 5)))
	return 5

## A creature at 0 hit points still making death saves (not yet stable or dead).
func dying(o: Dictionary) -> bool:
	return alive(o) and o.get("kind", "") == "pc" and int(o.get("hp", 1)) <= 0 and not o.death.get("stable", false) \
		and not o.death.get("dead", false) and not beyond_death(o)

## Make `t` stable (PHB p.197): it stops rolling death saves, and both tallies reset to zero.
func make_stable(t: Dictionary) -> void:
	t.death.stable = true
	t.death.s = 0
	t.death.f = 0

## The Stabilize action: a DC 10 Wisdom (Medicine) check on a dying creature within 5 ft (PHB p.197).
## Poison, fear and exhaustion give disadvantage; Reliable Talent applies. Returns whether it worked.
func stabilize_check(c: Dictionary, t: Dictionary) -> bool:
	if t.is_empty() or not dying(t):
		log_line("[color=#888]Only a dying creature (0 hit points, not yet stable) can be stabilized.[/color]")
		return false
	if dist(c, t) > 5:
		log_line("[color=#888]%s must be within 5 ft of %s to give first aid.[/color]" % [nm(c), nm(t)])
		return false
	var adv: int = 0
	if exhaustion(c) >= 1 or has_cond(c, "poisoned") or has_cond(c, "frightened"):
		adv = -1
	var r: Dictionary = Dice.roll_d20(adv, c.tags.has("halfling_lucky"))
	_reliable(c, "medicine", r)
	var b: int = skill_bonus(c, "medicine")
	var tot: int = int(r.roll) + b
	var ok: bool = tot >= 10
	dice_event(c.id, "Medicine (stabilize)", d20_faces(r), b, tot, "SUCCESS" if ok else "FAIL", t.id)
	if ok:
		make_stable(t)
		log_line("%s gives %s first aid (Medicine %d vs DC 10): [color=#9fe39f]%s is stable.[/color]" % [nm(c), nm(t), tot, nm(t)])
		float_text(t.id, "Stable", "#9fe39f")
	else:
		log_line("%s tries to stabilize %s (Medicine %d vs DC 10) but fails." % [nm(c), nm(t), tot])
	return ok

func _death_save(c: Dictionary) -> void:
	if c.death.stable:
		log_line("%s is unconscious but stable." % nm(c))
		return
	# Periapt of Wound Closure: a dying wearer stabilizes at the start of its turn.
	if c.get("tags", {}).has("wound_closure"):
		c.death.stable = true
		log_line("%s's Periapt of Wound Closure glows: %s is stable." % [nm(c), nm(c)])
		return
	# A death save is a saving throw: a halfling's Lucky rerolls a natural 1.
	# Inspiration (PHB p.125): a death save is a saving throw, so it can be rolled with advantage.
	# Tokens of the Departed (Phantom 9th): holding a soul trinket, advantage on death saves.
	var dadv: bool = int(c.get("soul_trinkets", 0)) > 0 or spend_inspiration(c, "death save")
	var drr: Dictionary = Dice.roll_d20(1 if dadv else 0, c.tags.has("halfling_lucky"))
	var r: int = int(drr.roll)
	if r == 20:
		c.hp = 1
		c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		dice_event(c.id, "Death save", d20_faces(drr), 0, 20, "SUCCESS")
		log_line("%s rolls a natural 20 on a death save and regains 1 HP!" % nm(c))
		float_text(c.id, "Nat 20!", "#ffd166")
		sync_move(c)
		return
	if r == 1:
		c.death.f += 2
	elif r >= 10:
		c.death.s += 1
	else:
		c.death.f += 1
	dice_event(c.id, "Death save", d20_faces(drr), 0, r, "SUCCESS" if r >= 10 else "FAIL")
	log_line("%s makes a death saving throw: %d (successes %d, failures %d)" % [nm(c), r, c.death.s, c.death.f])
	if c.death.f >= 3:
		_kill(c, "failed death saves")
	elif c.death.s >= 3:
		make_stable(c)
		log_line("%s is now stable." % nm(c))
	# Defy Death (Undying 6th): a successful death save restores 1d8 + CON hit points (once per long rest).
	if r >= 10 and not c.death.dead and res_left(c, "defy_death") > 0:
		spend_res(c, "defy_death")
		c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		c.hp = 0
		heal_creature(c, maxi(1, Dice.d(8) + int(c.mods.con)), c, "Defy Death")
		sync_move(c)

## Celestial Resilience (Celestial 10th): after a short or long rest the warlock gains warlock level + CHA temp HP,
## and up to five allies it can see gain half its warlock level + CHA.
func _rest_temp_hp(c: Dictionary) -> void:
	if not c.features.has("celestial_resilience"):
		return
	var wl: int = int(c.class_levels.get("warlock", 10))
	var cha: int = maxi(0, int(c.mods.cha))
	grant_temp_hp(c, wl + cha, "Celestial Resilience")
	var n := 0
	for o in allies_of(c, false):
		if n >= 5 or not alive(o) or o.hp <= 0 or o.kind == "summon":
			continue
		grant_temp_hp(o, wl / 2 + cha, "Celestial Resilience")
		n += 1

## Rage Beyond Death: once the rage is over, a zealot still at 0 HP dies if it has three failed death saves,
## and otherwise falls unconscious as usual.
func _beyond_death_lapse(c: Dictionary) -> void:
	if not c.get("beyond", false) or has_tag(c, "rage") or has_tag(c, "strength_before_death"):
		return
	c.erase("beyond")
	if c.hp > 0 or c.death.dead:
		return
	if int(c.death.f) >= 3:
		_kill(c, "failed death saves")
		return
	if c.features.has("strength_before_death") and not c.features.has("rage_beyond_death"):
		log_line("  [color=#ff5050]%s's strength gives out: %s falls unconscious![/color]" % [nm(c), nm(c)])
	else:
		log_line("  [color=#ff5050]%s's rage ends and %s falls unconscious![/color]" % [nm(c), nm(c)])
	add_effect(c, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
	end_concentration(c, true)

## Retaliation (Berserker 14th): a melee weapon attack against `src`.
func _retaliate(c: Dictionary, src: Dictionary) -> void:
	var atk := best_melee(c)
	if atk.is_empty() or dist(c, src) > int(atk.get("reach", 5)):
		return
	log_line("%s retaliates against %s!" % [nm(c), nm(src)])
	_attack_with(c, src, atk, {"opportunity": true})

## Sword of Answering: the reaction attack against a creature within 5 ft that just damaged the wielder, with advantage.
func _counterstrike(c: Dictionary, src: Dictionary) -> void:
	var atk: Dictionary = {}
	for a in attacks_of(c):
		if str(a.get("item", "")).begins_with("sword_of_answering") and a.get("melee", true) and not a.get("thrown", false):
			atk = a
			break
	if atk.is_empty() or dist(c, src) > int(atk.get("reach", 5)):
		return
	log_line("%s answers %s with a blow of the %s!" % [nm(c), nm(src), str(atk.get("name", "sword"))])
	_attack_with(c, src, atk, {"opportunity": true, "adv": 1})

## Teleport `c` up to `ft` feet to the open cell farthest from its enemies (Misty Escape, Swarming Dispersal).
func _escape_to_safety(c: Dictionary, ft: int) -> void:
	var best: Vector2i = c.pos
	var best_v := -1
	var r: int = ft / 5
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var p: Vector2i = c.pos + Vector2i(dx, dy)
			if not in_bounds(p) or blocks_move(p) or (p != c.pos and not creature_at(p, c.id).is_empty()):
				continue
			var near := 9999
			for o in enemies_of(c):
				if alive(o) and o.has("pos"):
					near = mini(near, cheb(o.pos, p))
			if near > best_v:
				best_v = near
				best = p
	if best != c.pos:
		teleport(c, best)

func end_turn() -> void:
	settle_pending_hit()
	settle_fliers()
	var c = current()
	if c.is_empty():
		return
	_tick_damage(c, "end")
	CS.end_turn(self, c)   # armory chat 14: a talisman burns the wrong hands; a sentient item counts the foes let be
	# Repeat saves for "save ends" effects.
	for e in c.effects.duplicate():
		var se = e.get("save_ends", null)
		if se is Dictionary and not se.is_empty() and alive(c):
			log_line("%s tries to shake off %s." % [nm(c), e.get("name", "an effect")])
			# "either": the creature picks which ability to save with each time (Nature's Wrath: STR or DEX).
			var sab: String = best_save(c, se.either) if se.get("either", null) is Array else str(se.ability)
			if saving_throw(c, sab, int(se.dc), C(e.get("src", "")), {"spell": not e.get("cd", false), "cd": e.get("cd", false), "magic": true, "cond": e.get("cond", ""), "disease": e.get("disease", false)}):
				c.effects.erase(e)
				log_line("  %s is no longer affected by %s." % [nm(c), e.get("name", "")])
				sync_move(c)
	# Potion of Poison (DMG p.188): each successful save takes 1d6 off the poison's damage; at 0 it ends.
	for e in c.effects.duplicate():
		var pp = e.get("potion_poison", null)
		if pp is Dictionary and alive(c) and e in c.effects:
			if saving_throw(c, "con", int(pp.get("dc", 13)), {}, {"cond": "poisoned", "dmg_type": "poison"}):
				pp.n = int(pp.get("n", 3)) - 1
				if int(pp.n) <= 0:
					c.effects.erase(e)
					log_line("  %s shakes off the poison." % nm(c))
				else:
					e.tick_damage = {"dice": "%dd6" % int(pp.n), "type": "poison", "when": "start"}
					log_line("  The poison weakens (%dd6 now)." % int(pp.n))
	# Protective Spirit (Oath of Redemption 15th): below half HP and not incapacitated, regain 1d6 + half the
	# paladin level at the end of the turn.
	if c.features.has("protective_spirit") and alive(c) and c.hp > 0 and c.hp < eff_max_hp(c) / 2.0 and not is_incapacitated(c):
		heal_creature(c, Dice.roll("1d6").total + int(c.class_levels.get("paladin", 15)) / 2, c, "Protective Spirit")
	_save_countdowns(c)
	_end_turn_spells(c)
	_aura_triggers(c, "end_turn")
	_zone_triggers(c, "end_turn")
	_stone_rune(c)
	_skirmisher(c)
	_guardian_pull(c)
	_guardian_spirit(c)
	_echo_leash(c)
	_panache_leash(c)
	tick_effects(c.id, "end")
	# Rage ends early when the barbarian's turn ends and it hasn't attacked a hostile creature or
	# taken damage since its last turn.
	# Persistent Rage (barbarian 15th): the rage only ends when the barbarian chooses or falls unconscious.
	if has_tag(c, "rage") and not c.get("rage_kept", true) and not c.features.has("persistent_rage"):
		remove_effects_where(c, func(e): return e.get("tag", "") == "rage")
		log_line("%s's rage fades: no attack made and no damage taken this round." % nm(c))
	c.rage_kept = false
	# Strength before Death: the extra turn is over.
	if c.get("extra_turn", false):
		c.erase("extra_turn")
		remove_effects_where(c, func(e): return e.get("tag", "") == "strength_before_death")
	_beyond_death_lapse(c)
	_frenzy_check(c)
	if c.has("toggles"):
		c.toggles.erase("reckless")
	c.hidden = c.get("hidden", false) and c.turn.get("stayed_hidden", true)
	_legendary_window(c)
	_advance()

## Berserker Frenzy: when a rage it frenzied in ends, the barbarian suffers a level of exhaustion.
func _frenzy_check(c: Dictionary) -> void:
	if c.get("frenzied", false) and not has_tag(c, "rage"):
		c.frenzied = false
		log_line("%s's frenzy leaves them exhausted." % nm(c))
		add_effect(c, {"name": "Exhaustion", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})

## Flesh to Stone, Contagion: the creature saves at the end of each of its turns, counting successes
## and failures. Three failures bring on the "on_fail" effect (petrified, a disease); three successes
## end the spell for it. save_count: {ability, fails, successes, on_fail: {effect data}}.
func _save_countdowns(c: Dictionary) -> void:
	for e in c.effects.duplicate():
		var sc = e.get("save_count", null)
		if not sc is Dictionary or not e in c.effects or not alive(c):
			continue
		var src = C(str(e.get("src", "")))
		log_line("%s struggles against %s." % [nm(c), e.get("name", "an effect")])
		if saving_throw(c, str(sc.get("ability", "con")), int(e.get("dc", 10)), src, {"spell": true, "disease": e.get("disease", false)}):
			e.successes = int(e.get("successes", 0)) + 1
		else:
			e.fails = int(e.get("fails", 0)) + 1
		log_line("  (%d success%s, %d failure%s)" % [int(e.get("successes", 0)), "" if int(e.get("successes", 0)) == 1 else "es", int(e.get("fails", 0)), "" if int(e.get("fails", 0)) == 1 else "s"])
		if int(e.get("fails", 0)) >= int(sc.get("fails", 3)):
			c.effects.erase(e)
			var of = sc.get("on_fail", null)
			if of is Dictionary:
				var ne = _make_effect(src if not src.is_empty() else c, Data.spell(str(e.get("spell", ""))), of, int(e.get("dc", 10)), "")
				# The final effect outlasts the caster's concentration (a petrified creature stays stone).
				ne.conc = false
				add_effect(c, ne)
				log_line("  %s succumbs: %s." % [nm(c), ne.get("name", "")])
		elif int(e.get("successes", 0)) >= int(sc.get("successes", 3)):
			c.effects.erase(e)
			log_line("  %s throws off %s." % [nm(c), e.get("name", "")])
			if e.get("conc", false) and not src.is_empty() and src.conc.get("spell", "") == e.get("spell", ""):
				end_concentration(src, true)

## End-of-turn spell upkeep on the creature whose turn it was.
func _end_turn_spells(c: Dictionary) -> void:
	# Wild Magic Surge (glow): a creature ending its turn within 5 ft of the glowing sorcerer is blinded until the end of its next turn.
	for o in all_combatants():
		if o.id != c.id and has_tag(o, "surge_glow") and alive(o) and dist(o, c) <= 5 and not has_cond(c, "blinded"):
			log_line("  %s is blinded by %s's glow." % [nm(c), nm(o)])
			add_effect(c, {"name": "Surge: Dazzled", "cond": "blinded", "src": o.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			break
	# Compelled Duel: ending a turn more than 30 ft from the target ends the spell.
	var held: Dictionary = duel_target(c)
	if not held.is_empty() and c.has("pos") and held.has("pos") and dist(c, held) > 30:
		end_duel(c, "%s ended its turn more than 30 ft from %s" % [str(c.name), str(held.name)])
	# Delayed Blast Fireball: the bead grows 1d6 for every turn it waits.
	var bead = c.conc.get("bead", null) if c.get("conc", null) is Dictionary else null
	if bead is Dictionary:
		bead.extra = int(bead.get("extra", 0)) + 1
		log_line("The bead of fire glows brighter (+%dd6)." % int(bead.extra))
	for e in c.effects.duplicate():
		match str(e.get("tag", "")):
			# Reality Break: save at the end of each turn; a failure tears reality again.
			"reality_break":
				var rsrc = C(str(e.get("src", "")))
				if saving_throw(c, "wis", int(e.get("dc", 15)), rsrc, {"spell": true}):
					c.effects.erase(e)
					log_line("  Reality knits itself back together around %s." % nm(c))
					if not rsrc.is_empty() and rsrc.conc.get("spell", "") == "reality_break":
						end_concentration(rsrc, true)
				elif not rsrc.is_empty():
					_reality_tear(rsrc, c)
			# Blink: on 11+ the caster slips into the Ethereal Plane until the start of its next turn.
			"blink":
				var r: int = Dice.d20()
				if r >= 11:
					add_effect(c, {"name": "Ethereal", "pocket": "ethereal:" + c.id, "src": c.id, "spell": "blink", "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
					log_line("%s blinks away to the Ethereal Plane (%d)." % [nm(c), r])
				else:
					log_line("%s stays put (Blink %d)." % [nm(c), r])

func _advance() -> void:
	if s.order.is_empty():
		return
	# Creatures that vanished during this turn (a familiar at 0 HP) leave the order now, the one whose turn
	# is ending included.
	var ending_gone: bool = current().get("gone", false)
	purge_gone(true)
	if ending_gone:
		s.turn = int(s.turn) - 1
	if s.order.is_empty():
		end_combat()
		return
	# Thief's Reflexes (Thief 17th): a second turn in the first round, at the thief's initiative minus 10. It is
	# queued once the next creature in the order rolled lower than that (or the round is about to end).
	if int(s.get("round", 0)) == 1:
		var here: int = s.order.find(str(s.resume_id)) if s.has("resume_id") else int(s.turn)
		var nxt_i: int = here + 1
		var nxt_init: int = -999 if nxt_i >= s.order.size() else int(C(str(s.order[nxt_i])).get("init", -999))
		for cid in s.order:
			var tc: Dictionary = C(str(cid))
			if tc.get("reflex_turn", false) and nxt_init < int(tc.get("init", 0)) - 10:
				tc.erase("reflex_turn")
				tc.extra_why = "Thief's Reflexes"
				if not s.get("extra_turns", null) is Array:
					s.extra_turns = []
				s.extra_turns.append(str(cid))
	# Strength before Death (Samurai 18th): an extra turn right after the current one. The order then carries on
	# after the creature whose turn it was.
	var extra = s.get("extra_turns", [])
	while extra is Array and not extra.is_empty():
		var xid := str(extra.pop_front())
		var xi: int = s.order.find(xid)
		var xc: Dictionary = C(xid)
		if xi < 0 or xc.is_empty() or not alive(xc) or xc.get("death", {}).get("dead", false):
			continue
		if not s.has("resume_id"):
			s.resume_turn = int(s.turn)
			s.resume_id = str(s.order[clampi(int(s.turn), 0, s.order.size() - 1)])
		s.turn = xi
		xc.extra_turn = true
		log_line("[color=#ffd166]%s takes an extra turn (%s).[/color]" % [nm(xc), str(xc.get("extra_why", "Strength before Death"))])
		xc.erase("extra_why")
		begin_turn(xc)
		return
	if s.has("resume_id"):
		var ri: int = s.order.find(str(s.resume_id))
		s.turn = ri if ri >= 0 else clampi(int(s.get("resume_turn", s.turn)), 0, s.order.size() - 1)
		s.erase("resume_id")
		s.erase("resume_turn")
	var n: int = s.order.size()
	for i in n:
		s.turn = int(s.turn) + 1
		if s.turn >= n:
			s.turn = 0
			s.round = int(s.round) + 1
			s.clock = int(s.get("clock", 0)) + 1
			log_line("[color=#ffd166][b]Round %d[/b][/color]" % s.round)
			_tick_orphan_effects()
		var nxt = C(s.order[s.turn])
		# A mount whose rider got down this round has already moved, under the rider.
		var rode: bool = int(nxt.get("skip_round", -1)) == int(s.round)
		nxt.erase("skip_round")
		if alive(nxt) and not (nxt.kind != "pc" and nxt.hp <= 0) and not rode:
			begin_turn(nxt)
			return
		# A dead or banished creature's turn is skipped, but effects timed on its turns
		# (a slain caster's Guiding Bolt, a dead monster's poison) still run out.
		if not nxt.is_empty():
			_tick_items(nxt.id)
			_tick_ropes(nxt.id)
			tick_effects(nxt.id, "start")
			tick_effects(nxt.id, "end")
	# Nobody can act.
	end_combat()

## Effects timed on the turns of a creature that is no longer in the initiative order
## (removed by the DM, or never in it) tick once per round so they don't last forever.
func _tick_orphan_effects() -> void:
	var seen = {}
	for o in all_combatants():
		for e in o.effects:
			var tc: String = e.get("tick_cid", "")
			if tc == "" or tc == "none" or tc in s.order:
				continue
			seen[tc] = true
	for it in ground_items().duplicate():
		if not str(it.get("src", "")) in s.order:
			seen[str(it.get("src", ""))] = true
	for tc in seen:
		tick_effects(tc, "start")
		_tick_items(tc)
		tick_effects(tc, "end")

func side_defeated() -> String:
	var party = false
	var enemy = false
	# A fight of some creatures only (Adventure mode): monsters elsewhere on the map aren't part of it.
	var only: bool = s.get("fight_only", false)
	# Animals and summons don't hold a fight by themselves once the characters in it are down. When no character
	# was in it to begin with (monsters came upon a mule left behind), it lasts as long as they do.
	var beasts: bool = only and not s.order.any(func(id): return str(C(str(id)).get("kind", "")) == "pc")
	for c in all_combatants():
		if not alive(c) or c.hp <= 0:
			continue
		if c.kind == "summon" and not (beasts and c.team == "party"):
			continue
		if only and not c.id in s.order:
			continue
		if c.team == "party": party = true
		else: enemy = true
	if s.in_combat and not enemy: return "enemy"
	if s.in_combat and not party: return "party"
	return ""

# ================================================================ zones & auras

## Zone triggers (zone.data.trigger):
##   start_turn (default): a creature starting its turn inside, or entering it for the first time on a turn
##                         (unless "enter": false, e.g. Stinking Cloud).
##   end_turn:             a creature ending its turn inside, or entering it (Create Bonfire, Flaming Sphere).
##   move:                 every 5 ft a creature moves inside it (Spike Growth).
## Each zone affects a creature at most once per turn (except "move" zones). "enemies_only" spares the caster's side.
func _zone_triggers(c: Dictionary, when := "start_turn") -> void:
	for z in s.zones.duplicate():
		if not z in s.zones or not alive(c) or c.hp <= 0 and c.kind != "pc":
			continue
		var trig: String = z.data.get("trigger", "start_turn")
		if trig != when or not _zone_applies(z, c) or not _in_zone(z, c, c.pos):
			continue
		if not _zone_once(z, c):
			continue
		log_line("%s %s its turn inside %s." % [nm(c), "starts" if when == "start_turn" else "ends", z.name])
		_resolve_area_effect(C(z.src), c, z.data, int(z.dc), z.spell, z.get("upl", 0), z)

func _zone_applies(z: Dictionary, c: Dictionary) -> bool:
	if rope_space(c) != "":
		return false
	var src = C(z.get("src", ""))
	if z.data.get("enemies_only", false) and not src.is_empty() and not hostile(src, c):
		return false
	# "Any creature other than you" (Dust Devil).
	if z.data.get("not_caster", false) and z.get("src", "") == c.id:
		return false
	return true

func _in_zone(z: Dictionary, c: Dictionary, at: Vector2i) -> bool:
	for p in occupied_cells(c, at):
		if p in z.cells:
			return true
	return false

## Marks zone `z` as having affected `c` this turn; false if it already did.
func _zone_once(z: Dictionary, c: Dictionary) -> bool:
	var key = "t%d" % int(s.get("turn_serial", 0))
	if not z.has("hit"):
		z.hit = {}
	if z.hit.get(c.id, "") == key:
		return false
	z.hit[c.id] = key
	return true

## A creature moved (walked, or was pushed or teleported) from `from` to `to`: zones it entered
## for the first time this turn, and "move" zones it travelled through, take effect.
func _zone_enter(c: Dictionary, from: Vector2i, to: Vector2i) -> void:
	if not s.in_combat:
		return
	_cauterizing_enter(c, from, to)
	for z in s.zones.duplicate():
		if not z in s.zones or not alive(c) or (c.hp <= 0 and c.kind != "pc"):
			continue
		if not _zone_applies(z, c) or not _in_zone(z, c, to):
			continue
		var trig: String = z.data.get("trigger", "start_turn")
		if trig == "move":
			log_line("%s moves through %s." % [nm(c), z.name])
			_resolve_area_effect(C(z.src), c, z.data, int(z.dc), z.spell, z.get("upl", 0), z)
			continue
		if _in_zone(z, c, from) or not z.data.get("enter", true) or trig == "none":
			continue
		if not _zone_once(z, c):
			continue
		log_line("%s enters %s." % [nm(c), z.name])
		_resolve_area_effect(C(z.src), c, z.data, int(z.dc), z.spell, z.get("upl", 0), z)
	# Auras with a damaging or controlling effect (Spirit Guardians) also hit creatures that move into them.
	for o in all_combatants():
		if not alive(o) or o.id == c.id or not alive(c) or not same_space(o, c):
			continue
		for e in o.effects:
			var a: Dictionary = e.get("aura", {})
			if a.is_empty() or not (a.has("damage") or a.has("save")) or a.get("trigger", "start_turn") != "start_turn":
				continue
			if a.get("enemies_only", false) and not hostile(o, c):
				continue
			if a.get("allies_only", false) and hostile(o, c):
				continue
			var r: int = int(a.get("radius", 10))
			if _dist_from(c, to, o) * 5 > r or _dist_from(c, from, o) * 5 <= r:
				continue
			if not _zone_once(e, c):
				continue
			log_line("%s moves into %s's %s." % [nm(c), o.name, e.get("name", "aura")])
			_resolve_area_effect(o, c, a, int(e.get("dc", best_spell_dc(o))), e.get("spell", ""), int(e.get("upl", 0)))
			break
	# Avenging Angel: entering the aura of menace for the first time in the battle.
	for o in all_combatants():
		if o.id != c.id and alive(o) and alive(c) and has_tag(o, "avenging_angel") and same_space(o, c) \
				and _dist_from(c, to, o) * 5 <= 30 and _dist_from(c, from, o) * 5 > 30:
			_angel_menace(o, c)

func _aura_triggers(c: Dictionary, trigger: String) -> void:
	for a in _auras_affecting(c):
		var aura: Dictionary = a.aura
		if aura.get("trigger", "start_turn") != trigger:
			continue
		var src: Dictionary = a.src
		# Twilight Sanctuary ends early if the cleric is incapacitated.
		if a.effect.get("tag", "") == "twilight_sanctuary" and is_incapacitated(src):
			remove_effect(src, a.effect.eid)
			log_line("%s's Twilight Sanctuary fades." % nm(src))
			continue
		if aura.get("twilight", false):
			# The cleric picks one: end a charm or fear on the creature, or grant temporary HP.
			var hold: Array = c.effects.filter(func(e): return e.get("cond", "") in ["charmed", "frightened"])
			if not hold.is_empty():
				var he: Dictionary = hold[0]
				remove_effect(c, he.eid)
				log_line("  The twilight soothes %s: %s ends (Twilight Sanctuary)." % [nm(c), he.get("name", he.cond)])
				continue
		if aura.has("temp_hp"):
			var amt: int = Dice.roll(aura.temp_hp).total
			grant_temp_hp(c, amt, a.effect.get("name", "aura"))
			continue
		if not aura.has("damage") and not aura.has("save"):
			continue
		if trigger == "start_turn" and not _zone_once(a.effect, c):
			continue
		log_line("%s is caught in %s's %s." % [nm(c), src.name, a.effect.get("name", "aura")])
		_resolve_area_effect(src, c, aura, int(a.effect.get("dc", best_spell_dc(src))), a.effect.get("spell", ""), int(a.effect.get("upl", 0)))

func _resolve_area_effect(src: Dictionary, t: Dictionary, data: Dictionary, dc: int, spell_id: String, upl: int, zone: Dictionary = {}) -> void:
	# A Symbol that has gone off (armory chat 3).
	if data.has("symbol"):
		_symbol_hit(src, t, str(data.symbol), dc)
		return
	# Healing zones (Healing Spirit) mend only the caster's side, and use up a charge each time.
	if data.has("heal"):
		if not src.is_empty() and hostile(src, t):
			return
		if t.hp >= t.max_hp:
			return
		var hd: String = str(data.heal)
		var hcb = Data.spell(spell_id).get("combat", null)
		if upl > 0 and hcb is Dictionary and str(hcb.get("upcast_heal", "")) != "":
			hd = Dice.add(hd, Dice.times(hcb.upcast_heal, upl))
		# The caster's healing boosts apply each time the spell heals (Disciple of Life, Supreme Healing...).
		var hsp: Dictionary = Data.spell(spell_id)
		var hslot: int = int(hsp.get("level", 0)) + upl if int(hsp.get("level", 0)) > 0 else 0
		var hamt: int = spell_heal_amount(src, t, hd, hslot) if not src.is_empty() else Dice.roll(hd, {"max": mod_any(t, "max_heal")}).total
		heal_creature(t, hamt, src, hsp.get("name", ""))
		_use_zone_charge(zone)
		return
	# Gas that only works on creatures that breathe (Stinking Cloud).
	# Undying Nature (Undying 10th): a warlock who can hold its breath indefinitely doesn't breathe the gas in.
	if data.get("poison_gas", false) and ("poison" in t.immune or "poisoned" in t.cond_immune or t.get("features", {}).has("undying_nature")):
		log_line("  %s is unaffected by the gas." % nm(t))
		return
	# Sleet Storm, Earthquake: a concentrating creature inside must save or lose its spell.
	if data.get("conc_check", false) and not t.conc.is_empty():
		log_line("  %s fights to keep concentrating." % nm(t))
		if not saving_throw(t, "con", dc, src, {"concentration": true}):
			end_concentration(t)
	_use_zone_charge(zone)
	var ok = false
	if data.has("save"):
		ok = saving_throw(t, data.save, dc, src, {"spell": true, "cond": data.get("effect", {}).get("condition", "") if data.get("effect", null) is Dictionary else "", "dmg_type": _first_dmg_type(data.get("damage", []))})
	if data.has("damage"):
		var parts: Array = []
		var first = true
		var half: bool = data.get("half_on_save", false)
		var evade: bool = data.get("save", "") == "dex" and t.features.has("evasion")
		var cb = Data.spell(spell_id).get("combat", null)
		for d in data.damage:
			var dice: String = d.dice
			if first and upl > 0 and cb is Dictionary and str(cb.get("upcast_dice", "")) != "":
				dice = Dice.add(dice, Dice.times(cb.upcast_dice, upl))
			first = false
			var amt: int = Dice.roll(dice).total
			if ok:
				amt = 0 if (evade or not half) else amt / 2
			elif evade and half:
				amt = amt / 2
			parts.append({"amount": amt, "type": d.type})
		if not parts.is_empty():
			apply_damage(t, parts, src, {"spell": true})
	if data.has("effect") and not ok and alive(t):
		var e = _make_effect(src, Data.spell(spell_id), data.effect, dc, data.get("save", ""))
		# Stacking effects (Sickening Radiance's exhaustion): each failure adds another level.
		if data.effect.get("stacking", false):
			var n: int = 1
			for old in t.effects:
				if old.get("spell", "") == spell_id and old.get("src", "") == e.src:
					n += 1
			e.name = "%s %d" % [e.name, n]
		var exists = false
		for old in t.effects:
			if old.get("name", "") == e.get("name", "") and old.get("src", "") == e.get("src", ""):
				exists = true
		if not exists:
			add_effect(t, e)
	# Caltrops: a creature that fails stops moving for the turn.
	if not ok and alive(t) and data.get("stop_on_fail", false) and is_current(t) and t.get("turn", {}).has("action"):
		t.turn.speed_zero = true
		log_line("  %s has to stop moving." % nm(t))
	if not ok and alive(t):
		var center: Vector2 = center_of(src) if src.has("pos") else Vector2(t.pos)
		if zone.has("center") and zone.center is Vector2i:
			center = Vector2(zone.center) if corner_area(zone.get("area", {}), bool(zone.get("self_area", false))) else Vector2(zone.center) + Vector2(0.5, 0.5)
		_forced_move(src, t, data, center, upl)
		# Stinking Cloud: the creature spends its action retching.
		if data.get("lose_action", false) and is_current(t) and t.get("turn", {}).has("action"):
			t.turn.action = 0
			log_line("  %s retches and loses its action." % nm(t))

# ---------------------------------------------------------------- shared spell mechanics

## Drop creatures a spell can't affect:
##   only_types / immune_types: creature types (Charm Person: humanoids; Cause Fear: not undead or constructs)
##   max_int: beasts too clever are unaffected (Animal Friendship: INT 3 or less)
##   near_first: extra targets must be within this many feet of the first (Chain Lightning 30, Acid Splash 5)
func _filter_spell_victims(c: Dictionary, cbd: Dictionary, victims: Array) -> Array:
	var only: Array = cbd.get("only_types", [])
	var immune: Array = cbd.get("immune_types", [])
	var max_int: int = int(cbd.get("max_int", 99))
	var out: Array = []
	for t in victims:
		var typ: String = str(t.get("type", "humanoid"))
		if t.get("kind", "") == "pc":
			typ = "humanoid"
		var ok: bool = true
		if not only.is_empty() and not typ in only:
			ok = false
		if typ in immune:
			ok = false
		if int(t.get("scores", {}).get("int", 10)) > max_int:
			ok = false
		if not ok:
			log_line("  %s is unaffected." % nm(t))
			continue
		out.append(t)
	var near: int = int(cbd.get("near_first", 0))
	if near > 0 and out.size() > 1:
		var first: Dictionary = out[0]
		var kept: Array = [first]
		for t in out.slice(1):
			if dist(first, t) <= near:
				kept.append(t)
			else:
				log_line("  %s is too far from %s to be caught." % [nm(t), nm(first)])
		out = kept
	return out

## Riders on the caster that also add to spell attacks (Spirit Shroud: any attack against a creature
## within 10 ft, and the target can't regain hit points until the caster's next turn).
## Order's Wrath: an ally of the cursing cleric hits the cursed creature with an attack: 2d8 psychic, curse ends.
func orders_wrath_bonus(c: Dictionary, t: Dictionary, crit: bool) -> int:
	for e in t.effects:
		if e.get("tag", "") != "orders_wrath" or str(e.get("src", "")) == c.id:
			continue
		var cleric := C(str(e.get("src", "")))
		if cleric.is_empty() or hostile(cleric, c):
			continue
		remove_effect(t, e.eid)
		return Dice.roll("2d8", {"crit": crit}).total
	return 0

func _spell_attack_riders(c: Dictionary, t: Dictionary, crit: bool) -> Array:
	var out: Array = []
	var ow: int = orders_wrath_bonus(c, t, crit)
	if ow > 0:
		out.append({"amount": ow, "type": "psychic"})
	for e in c.effects:
		var ex = e.get("mods", {}).get("extra_damage", null)
		if not ex is Dictionary or not e.get("any_attack", false):
			continue
		if int(e.get("within", 0)) > 0 and dist(c, t) > int(e.within):
			continue
		out.append({"amount": Dice.roll(str(ex.dice), {"crit": crit}).total, "type": str(ex.type)})
		_shroud_no_heal(c, t, e)
	return out

func _shroud_no_heal(c: Dictionary, t: Dictionary, e: Dictionary) -> void:
	if e.get("no_heal_on_hit", false) and alive(t):
		add_effect(t, {"name": "Shrouded", "src": c.id, "spell": e.get("spell", ""), "mods": {"no_heal": true}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})

## Push, pull or jostle a creature that failed a save (or was hit), from combat or zone data:
##   push: away from the caster      push_center: away from the area's centre
##   pull: toward the caster         pull_center: toward the area's centre
##   random_move: a few feet in a random direction (Infestation)
##   max_size: largest size affected ("large", "medium"...); move_per_slot: extra feet per slot level
func _forced_move(src: Dictionary, t: Dictionary, data: Dictionary, center: Vector2, upl: int) -> void:
	if not alive(t) or t.hp <= 0 or src.is_empty():
		return
	var ms: String = str(data.get("max_size", "gargantuan"))
	if size_rank(t) > int(SIZE_RANK.get(ms, 5)):
		return
	var extra: int = int(data.get("move_per_slot", 0)) * upl
	if int(data.get("push", 0)) > 0:
		push_creature(t, center_of(src), int(data.push) + extra)
	if int(data.get("push_center", 0)) > 0:
		push_creature(t, center, int(data.push_center) + extra)
	if int(data.get("pull", 0)) > 0:
		pull_creature(t, center_of(src), int(data.pull) + extra)
	if int(data.get("pull_center", 0)) > 0:
		pull_creature(t, center, int(data.pull_center) + extra)
	if int(data.get("random_move", 0)) > 0:
		var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
		var d: Vector2i = dirs[randi() % dirs.size()]
		pull_creature(t, center_of(t) + Vector2(d) * 10.0, int(data.random_move))

## Drag `t` up to `ft` feet straight toward a point, stopping at anything in the way or when it
## would get no closer.
func pull_creature(t: Dictionary, toward: Vector2, ft: int) -> void:
	# Dragged out of the saddle: the first 5 ft take the rider off its mount.
	if _thrown_from_saddle(t, Vector2i(toward.floor())):
		ft -= 5
	var start: Vector2i = t.pos
	var moved = false
	for i in ft / 5:
		var here: Vector2 = center_of(t)
		var dir: Vector2 = toward - here
		if dir.length() < 1.0:
			break
		var step := Vector2i(signi(roundi(dir.normalized().x * 1.4)), signi(roundi(dir.normalized().y * 1.4)))
		if step == Vector2i.ZERO:
			break
		var nxt: Vector2i = t.pos + step
		var ok = true
		for oc in occupied_cells(t, nxt):
			if blocks_move(oc) or not creature_at(oc, t.id).is_empty():
				ok = false
		if not ok or (here + Vector2(step)).distance_to(toward) >= here.distance_to(toward):
			break
		t.pos = nxt
		moved = true
		if _forced_trap(t):
			break
	if moved:
		events.append({"t": "move", "cid": t.id, "path": [t.pos]})
		log_line("  %s is pulled %d ft." % [nm(t), cheb(start, t.pos) * 5])
		release_broken_grapples()
		_zone_enter(t, start, t.pos)
		_mount_jolted(t)

## Dissonant Whispers: the target uses its reaction (if it has one) to run as far from `from` as it can.
func _flee(t: Dictionary, from: Dictionary) -> void:
	if not alive(t) or t.hp <= 0 or not can_react(t) or eff_speed(t) <= 0:
		return
	use_reaction(t)
	var reach = reachable(t, eff_speed(t))
	var best: Vector2i = t.pos
	var best_d: int = dist(t, from)
	for q in reach:
		if reach[q].get("occupied", false):
			continue
		var d: int = _dist_from(t, q, from)
		if d > best_d:
			best_d = d
			best = q
	if best != t.pos:
		log_line("  %s flees in terror." % nm(t))
		move(t, best, true)

## A burst of damage around a cell (Ice Knife's shards, Hail of Thorns, Lightning Arrow):
## {radius, save, half_on_save, damage: [...], upcast: dice per slot level}.
func _burst(c: Dictionary, spell_id: String, at: Vector2i, data: Dictionary, dc: int, upl: int) -> void:
	var cells = area_cells(c, {"shape": "sphere", "size": int(data.get("radius", 5)), "at": "square"}, at, false)
	fx("area", at, at, _dmg_color(data.get("damage", [{"type": "force"}])), cells, _dmg_sfx(data.get("damage", [])))
	# The burst's damage is rolled once for every creature it catches.
	var rolls: Array = []
	var first = true
	for d in data.get("damage", []):
		var dice: String = str(d.dice)
		if first and upl > 0 and str(data.get("upcast", "")) != "":
			dice = Dice.add(dice, Dice.times(str(data.upcast), upl))
		first = false
		rolls.append(Dice.roll(dice).total)
	for o in creatures_in_cells(cells, c.id if data.get("spare_caster", true) else ""):
		var ok: bool = false
		if data.has("save"):
			ok = saving_throw(o, str(data.save), dc, c, {"spell": true, "dmg_type": _first_dmg_type(data.get("damage", [])), "cover_from": Vector2(at) + Vector2(0.5, 0.5)})
		var parts: Array = []
		var di = 0
		for d in data.get("damage", []):
			var amt: int = int(rolls[di])
			di += 1
			if ok:
				amt = amt / 2 if data.get("half_on_save", false) else 0
			parts.append({"amount": amt, "type": str(d.type)})
		if not parts.is_empty():
			apply_damage(o, parts, c, {"spell": true})

## A zone with limited uses spends one; it vanishes when none are left.
func _use_zone_charge(zone: Dictionary) -> void:
	if zone.is_empty() or not zone.has("uses"):
		return
	zone.uses = int(zone.uses) - 1
	if int(zone.uses) <= 0 and zone in s.zones:
		s.zones.erase(zone)
		log_line("%s is spent." % zone.get("name", "The spell"))

func _halo_of_spores(c: Dictionary) -> void:
	for d in enemies_of(c):
		# Spreading Spores (Spores 10th): while the cube of spores lasts, the druid can't use the Halo reaction.
		if not _spores_zone(d).is_empty():
			continue
		if d.features.has("halo_of_spores") and can_react(d) and dist(d, c) <= 10:
			use_reaction(d)
			var lv: int = d.class_levels.get("druid", 2)
			var die = "1d4" if lv < 6 else ("1d6" if lv < 10 else ("1d8" if lv < 14 else "1d10"))
			if has_tag(d, "symbiotic"):
				die = Dice.times(die, 2)
			log_line("%s's Halo of Spores lashes %s." % [nm(d), nm(c)])
			var dc = best_spell_dc(d)
			if not saving_throw(c, "con", dc, d, {"magic": true}):
				apply_damage(c, [{"amount": Dice.roll(die).total, "type": "necrotic"}], d, {"magic": true})
			return

# ================================================================ movement
#
# Rules enforced here (5e 2014, PHB ch. 9):
# - Movement allowance = speed x (1 + Dashes), minus feet already moved. A speed change mid-turn
#   is applied straight away (speed 0 = no more movement).
# - Difficult terrain, and any other creature's space, costs 1 extra foot per foot.
# - You can move through an ally's space but not end there. You can move through a hostile
#   creature's space only if it is at least two sizes larger or smaller than you.
# - Standing up from prone costs half your speed. If you can't afford it you crawl (1 extra foot per foot).
# - A frightened creature can't willingly move closer to the source of its fear.
# - Leaving a hostile creature's reach provokes an opportunity attack if it can see you,
#   unless you Disengaged (Sentinel ignores Disengage; a Sentinel hit drops your speed to 0).

## Feet of movement left this turn. In the saddle it is the mount's: a controlled mount goes where the rider
## directs; an independent one moves on its own turn, so its rider has none.
func move_left(c: Dictionary) -> int:
	if not s.in_combat:
		return 9999
	if c.has("mount"):
		var m: Dictionary = mount_of(c)
		if not m.is_empty():
			return own_move_left(m) if is_controlled_mount(m) else 0
	return own_move_left(c)

## Feet of its own movement `c` has left this turn (what mounting and dismounting are paid from).
func own_move_left(c: Dictionary) -> int:
	if not s.in_combat:
		return 9999
	var t: Dictionary = c.get("turn", {})
	if t.is_empty() or t.get("speed_zero", false):
		return 0
	var sp: int = eff_speed(c)
	if sp <= 0:
		return 0
	var allowance: int = (sp + int(t.get("speed_bonus", 0))) * (1 + int(t.get("dashes", 0)))
	return maxi(0, allowance - int(t.get("moved", 0)))

## Refresh the cached "move" number that the HUD shows.
func sync_move(c: Dictionary) -> void:
	if not c.is_empty() and c.get("turn", {}) is Dictionary and not c.get("turn", {}).is_empty():
		c.turn.move = move_left(c)

func stand_cost(c: Dictionary) -> int:
	# Leap to Your Feet (Tipsy Sway, Drunken Master 6th): standing up takes only 5 ft of movement.
	if c.get("features", {}).has("tipsy_sway"):
		return 5
	return (eff_speed(c) + int(c.get("turn", {}).get("speed_bonus", 0))) / 2

func can_stand(c: Dictionary) -> bool:
	return has_cond(c, "prone") and c.hp > 0 and eff_speed(c) > 0 and move_left(c) >= stand_cost(c)

func _crawling(c: Dictionary) -> bool:
	return s.in_combat and has_cond(c, "prone") and c.hp > 0 and not can_stand(c)

## Feet available for travel: what's left after standing up if prone (and able to stand).
func move_budget(c: Dictionary) -> int:
	var left = move_left(c)
	if s.in_combat and has_cond(c, "prone") and c.hp > 0 and can_stand(c):
		return left - stand_cost(c)
	return left

## Creatures `c` is frightened of and can see.
func _fear_sources(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.effects:
		if e.get("cond", "") == "frightened":
			var src = C(e.get("src", ""))
			if alive(src) and src.id != c.id and can_see(c, src):
				out.append(src)
	return out

func _dist_from(c: Dictionary, at: Vector2i, o: Dictionary) -> int:
	var best = 9999
	for p in occupied_cells(c, at):
		for q in occupied_cells(o):
			best = mini(best, cheb(p, q))
	return best

## Who stands where, for pathfinding: {cell: creature}, the same answer creature_at(cell, exclude) gives
## (first creature in roster order wins), built once instead of scanning every creature for every cell.
func occupancy(exclude := "") -> Dictionary:
	var occ := {}
	for o in all_combatants():
		if o.id == exclude or not alive(o) or in_rope(o) or (o.has("mount") and not mount_of(o).is_empty()):
			continue
		for p in occupied_cells(o):
			if not occ.has(p):
				occ[p] = o
	return occ

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

## Binary min-heap on [cost, seq, cell]: lowest cost first, earliest pushed among equals (the order the old
## linear scan picked, so paths come out exactly as before).
static func _heap_push(h: Array, e: Array) -> void:
	h.append(e)
	var i := h.size() - 1
	while i > 0:
		var pi := (i - 1) >> 1
		var a: Array = h[i]
		var b: Array = h[pi]
		if a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]):
			h[i] = b
			h[pi] = a
			i = pi
		else:
			break

static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty():
		return top
	h[0] = last
	var n := h.size()
	var i := 0
	while true:
		var l := 2 * i + 1
		if l >= n:
			break
		var m := l
		var r := l + 1
		if r < n and (h[r][0] < h[l][0] or (h[r][0] == h[l][0] and h[r][1] < h[l][1])):
			m = r
		if h[m][0] < h[i][0] or (h[m][0] == h[i][0] and h[m][1] < h[i][1]):
			var t: Array = h[i]
			h[i] = h[m]
			h[m] = t
			i = m
		else:
			break
	return top

## Dijkstra over the grid. Returns {cell: {"cost": ft, "from": cell}} for reachable cells within budget.
## `goal`: stop as soon as that cell's cost is final (a move only needs the path there; out of a fight the
## budget is unlimited and a full search would cover the whole map). Cells reached so far are still returned.
func reachable(c: Dictionary, budget: int, goal = null) -> Dictionary:
	# A rider goes where its mount can (see steers); on an independent mount it stays put.
	if c.has("mount") and not mount_of(c).is_empty():
		var sm: Dictionary = steers(c)
		if not sm.is_empty():
			return reachable(sm, budget, goal)
		return {c.pos: {"cost": 0, "from": c.pos, "occupied": false}}
	var start: Vector2i = c.pos
	var dist_map = {start: {"cost": 0, "from": start}}
	# Heap entries: [priority, seq, cell, cost]. Out of a fight, a move toward `goal` steers the search at it
	# (A*: 5 ft per square of distance never overestimates). In a fight the search stays plain Dijkstra, so a
	# move takes the very path the movement preview showed (opportunity attacks along it).
	var aim: bool = goal != null and not s.in_combat
	var frontier: Array = [[0, 0, start, 0]]
	var seq := 1
	var dirs := _DIRS
	# The mover's footprint as offsets from its corner cell, and who stands where (looked up once).
	# `small`: the space it squeezes into where walls leave no room for all of it (PHB p.192; EngineBase.squeezed).
	var fsz: int = foot_sz(c)
	var foot: Array = square_cells(Vector2i.ZERO, fsz)
	var small: Array = square_cells(Vector2i.ZERO, fsz - 1) if fsz > 1 else []
	var occ: Dictionary = occupancy(c.id)
	var diff_cache := {}
	var pass_creatures: bool = mod_any(c, "pass_creatures")
	# Up in the air a flier passes over creatures whose heads it clears (it still can't stop above them).
	var high: bool = alt(c) > 0
	# The Fly spell grants flight through its effect (mods.fly).
	var flying: bool = (int(c.get("fly", 0)) > 0 and c.form.is_empty()) or mod_sum(c, "fly") > 0 or stormborn_flies(c)
	# Earthbind: no flying.
	if mod_any(c, "no_fly"):
		flying = false
	var enforce: bool = s.in_combat
	var crawl: bool = enforce and _crawling(c)
	# Armory chat 26: climbing out of a pit (Digging): the first step out costs the climb.
	var climb: int = 0 if flying else MapObjects.DIG.climb_cost(self, c)
	var fears: Array = _fear_sources(c) if enforce else []
	# Compelled Duel: no step may take the creature more than 30 ft from the caster.
	var leashes: Array = []
	if enforce:
		for e in c.effects:
			if int(e.get("mods", {}).get("leash", 0)) > 0 and not C(str(e.get("src", ""))).is_empty():
				leashes.append([C(str(e.src)), int(e.mods.leash)])
	# Doors: a monster the AI plays opens a closed, unlocked door in its way (MapObjects.opens_doors).
	# Traps the party knows about: its creatures route around them (they may still end a move on one).
	var doors: bool = MapObjects.opens_doors(c) and MapObjects.list(s).any(func(o): return MapObjects.is_door(o))
	var known_traps := {}
	for o in MapObjects.list(s):
		if MapObjects.is_trap(o) and MapObjects.avoids(self, c, o.pos):
			known_traps[o.pos] = true
	while not frontier.is_empty():
		var cur: Array = _heap_pop(frontier)
		var cost: int = cur[3]
		var p: Vector2i = cur[2]
		if cost > dist_map[p].cost:
			continue
		if goal != null and p == goal:
			break
		if p != start and known_traps.has(p):
			continue
		for d in dirs:
			var q: Vector2i = p + d
			var qfoot: Array = foot
			var squeeze := false
			if not _can_stand_path(c, q, flying, doors, occ, foot):
				# Too big for the gap: it squeezes through if a creature one size smaller would fit.
				if small.is_empty() or not _walls_in(c, q, foot, doors) or not _can_stand_path(c, q, flying, doors, occ, small):
					continue
				qfoot = small
				squeeze = true
			if d.x != 0 and d.y != 0:
				if blocks_move(Vector2i(p.x + d.x, p.y)) or blocks_move(Vector2i(p.x, p.y + d.y)):
					continue
			# Frightened: no step may bring you closer to what you fear.
			var nearer = false
			for f in fears:
				if _dist_from(c, q, f) < _dist_from(c, p, f):
					nearer = true
					break
			if nearer:
				continue
			var leashed = false
			for l in leashes:
				if _dist_from(c, q, l[0]) * 5 > int(l[1]) and _dist_from(c, q, l[0]) > _dist_from(c, p, l[0]):
					leashed = true
			if leashed:
				continue
			var step = 5
			if enforce:
				for off in qfoot:
					var oc: Vector2i = q + off
					var dif: bool = false
					if not flying:
						if diff_cache.has(oc):
							dif = diff_cache[oc]
						else:
							dif = is_difficult(oc, c)
							diff_cache[oc] = dif
					if dif or (occ.has(oc) and not pass_creatures and not (high and z_apart(c, occ[oc]))):
						step = 10
						break
			if crawl:
				step += 5
			# Squeezing: an extra foot for every foot (counted out of fights too, so a walk keeps to open ground).
			if squeeze:
				step += 5
			if climb > 0 and p == start:
				step += climb
			var nc = cost + step
			if nc > budget:
				continue
			if not dist_map.has(q) or nc < dist_map[q].cost:
				dist_map[q] = {"cost": nc, "from": p}
				if squeeze:
					dist_map[q].squeeze = true
				_heap_push(frontier, [nc + cheb(q, goal) * 5 if aim else nc, seq, q, nc])
				seq += 1
	# Mark cells occupied by others (you can pass through allies but not end there). An NPC (Quests) is a
	# nonhostile creature too: walk through, don't stop.
	var npcs := Quests.npc_cells(s)
	for q in dist_map.keys():
		dist_map[q].occupied = false
		if q == start:
			continue
		for off in (small if dist_map[q].get("squeeze", false) else foot):
			if occ.has(q + off) or npcs.has(q + off):
				dist_map[q].occupied = true
				break
	return dist_map

## Whether a wall (or the map's edge) cuts into footprint `foot` at `q`: a door the mover can open doesn't count.
func _walls_in(c: Dictionary, q: Vector2i, foot: Array, doors: bool) -> bool:
	for off in foot:
		var oc: Vector2i = q + off
		if cell(oc) == WALL and not (doors and in_bounds(oc) and MapObjects.door_passable(self, c, oc)):
			return true
	return false

func _truthy(v) -> bool:
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	if v is String:
		return v != ""
	return v != null

## `occ` / `foot`: reachable's precomputed occupancy and footprint (looked up here when not given).
func _can_stand_path(c: Dictionary, q: Vector2i, flying: bool, doors := false, occ = null, foot = null) -> bool:
	var cells: Array
	if foot == null:
		cells = occupied_cells(c, q)
	else:
		for off in foot:
			cells.append(q + off)
	for oc in cells:
		if not in_bounds(oc):
			return false
		var v = cell(oc)
		if v == WALL and doors and MapObjects.door_passable(self, c, oc):
			continue
		if v == WALL or (v == PIT and not flying):
			return false
		if v != WATER and water_only(c):
			return false
		var o = creature_at(oc, c.id) if occ == null else occ.get(oc, {})
		# A hostile creature's space can only be crossed if it is two or more sizes apart from you
		# (Kinetic Jaunt lets you move through any creature's space; Halfling Nimbleness, through any larger one's).
		if not o.is_empty() and hostile(o, c) and absi(size_rank(o) - size_rank(c)) < 2 and not mod_any(c, "pass_creatures") \
				and not (c.tags.has("halfling_nimbleness") and size_rank(o) > size_rank(c)) and not z_apart(c, o):
			return false
	return true

func path_to(c: Dictionary, dest: Vector2i, reach: Dictionary) -> Array:
	var path: Array = []
	if not reach.has(dest) or reach[dest].get("occupied", false):
		return path
	var p = dest
	while p != c.pos:
		path.push_front(p)
		p = reach[p].from
	return path

## Spend half your speed to stand up from prone. Returns false if you can't afford it.
func stand_up(c: Dictionary) -> bool:
	if not has_cond(c, "prone"):
		return true
	if s.in_combat:
		if not can_stand(c):
			return false
		c.turn.moved = int(c.turn.get("moved", 0)) + stand_cost(c)
	remove_effects_where(c, func(e): return e.get("cond", "") == "prone")
	log_line("%s stands up." % nm(c))
	sync_move(c)
	return true

## Move a combatant along a path to dest. Returns true if it moved at all. `place`: the DM is putting it
## somewhere by hand (free move), so traps don't go off and nobody looks around on the way.
func move(c: Dictionary, dest: Vector2i, free := false, place := false) -> bool:
	settle_pending_hit()
	if c.pos == dest and not in_rope(c):
		return false
	# Hide in Plain Sight: the camouflage is lost once the ranger moves.
	if has_tag(c, "camouflage"):
		remove_effects_where(c, func(e): return e.get("tag", "") == "camouflage")
		log_line("%s moves and loses the camouflage." % nm(c))
	# In the saddle: the mount does the moving, carrying its rider.
	if c.has("mount"):
		var ridden: Dictionary = mount_of(c)
		if not ridden.is_empty():
			if free or not steers(c).is_empty():
				return move(ridden, dest, free, place)
			log_line("[color=#888]%s is carried by %s, which moves on its own turn. Dismount to walk.[/color]" % [c.name, ridden.name])
			return false
	var enforce: bool = s.in_combat and not free
	var rider0: Dictionary = rider_of(c) if c.has("rider") else {}
	if enforce:
		if move_left(c) <= 0:
			return false
		# Standing up comes first if it's affordable; otherwise the creature crawls.
		if has_cond(c, "prone") and c.hp > 0 and can_stand(c):
			stand_up(c)
	# Leaving a Rope Trick space: the creature drops to the ground under the rope (which costs no
	# movement) and carries on from there. A cell it couldn't reach from there leaves it inside.
	if in_rope(c):
		var land: Vector2i = rope_landing(c)
		if dest != land:
			var held: Vector2i = c.pos
			c.pos = land
			var from_land = reachable(c, move_left(c) if enforce else 9999)
			c.pos = held
			if not from_land.has(dest) or from_land[dest].get("occupied", false):
				return false
		exit_rope(c)
		if c.pos == dest or not alive(c) or c.hp <= 0:
			return true
	var budget: int = move_left(c) if enforce else 9999
	var reach = reachable(c, budget, dest)
	var path = path_to(c, dest, reach)
	if path.is_empty():
		return false
	# Cover set by hand belongs to the spot: stepping out of it ends it (for a rider too).
	_leave_cover(c)
	if not rider0.is_empty():
		_leave_cover(rider0)
	var walked: Array = [c.pos]
	var prev: Vector2i = c.pos
	# Readied actions waiting for a creature to come into view or range (the Ready action).
	var watching: bool = enforce and _any_readied()
	var was_squeezed: bool = squeezed(c)
	var fsz: int = foot_sz(c)
	for step in path:
		var step_cost: int = int(reach[step].cost) - int(reach[prev].cost)
		# The squares it takes up on this step, as the search planned it (smaller where it squeezes).
		var step_cells: Array = square_cells(step, fsz - 1 if reach[step].get("squeeze", false) else fsz)
		# A trap spotted on the way: stop short of it rather than walk across (it can still be the destination).
		if not place and step != dest and step_cells.any(func(q): return MapObjects.avoids(self, c, q)):
			log_line("[color=#888]%s stops short of the trap.[/color]" % nm(c))
			break
		# A closed door in the way of a monster that opens doors: it opens it as it goes.
		var shut := false
		for q in step_cells:
			if cell(q) == WALL:
				var d: Dictionary = MapObjects.door_at(s, q)
				if d.is_empty() or not MapObjects.door_passable(self, c, q) or not MapObjects.open_on_the_way(self, c, d):
					shut = true
		if shut:
			break
		if enforce:
			# Re-check every step: a reaction (Sentinel, a grapple) can change speed mid-move.
			if step_cost > move_left(c):
				break
			_opportunity_attacks(c, prev, step)
			if not alive(c) or c.hp <= 0 or step_cost > move_left(c):
				break
			# The rider was knocked out of the saddle: the mount stops.
			if not rider0.is_empty() and rider_of(c).is_empty():
				break
		var seen_before: Dictionary = readied_watch() if watching else {}
		c.pos = step
		_carry_rider(c)
		walked.append(step)
		var came_from: Vector2i = prev
		prev = step
		if enforce:
			c.turn.moved = int(c.turn.get("moved", 0)) + step_cost
		# Moonbeam, Spike Growth, Spirit Guardians... trigger as the creature moves in.
		if enforce:
			_zone_enter(c, came_from, step)
			# ...and its rider goes in with it.
			var up: Dictionary = rider_of(c) if c.has("rider") else {}
			if not up.is_empty():
				_zone_enter(up, came_from, step)
			if not alive(c) or c.hp <= 0:
				break
		# Ashardalon's Stride: creatures the caster passes within 5 ft of take fire (once a turn each).
		if enforce:
			_trail_damage(c)
		# A readied attack or spell whose trigger this step just set off goes off now, interrupting the move.
		if watching and alive(c) and c.hp > 0:
			readied_check(seen_before, c)
		# Booming Blade detonates when the target willingly moves.
		for e in c.effects.duplicate():
			if e.get("tag", "") == "booming_blade":
				c.effects.erase(e)
				log_line("%s moves and the booming energy detonates!" % nm(c))
				apply_damage(c, [{"amount": Dice.roll(e.dice).total, "type": "thunder"}], C(e.src), {"spell": true})
		if not alive(c) or c.hp <= 0:
			break
		if not place:
			# Each step, the mover (and its rider) may notice a hidden trap or secret door ahead...
			if str(c.get("team", "")) == "party":
				var eyes: Array = [c]
				if c.has("rider") and not rider_of(c).is_empty():
					eyes.append(rider_of(c))
				MapObjects.notice(self, eyes)
			# ...and stepping on an armed trap sets it off and ends the move.
			var sprung: Dictionary = {}
			for q in occupied_cells(c):
				var trp: Dictionary = MapObjects.trap_at(s, q)
				if not trp.is_empty() and MapObjects.catches(self, trp, c):
					sprung = trp
					break
			if not sprung.is_empty():
				MapObjects.spring(self, sprung, c)
				break
			# Adventure mode: a monster that sees the walker stops the walk (and the fight starts after it).
			if step != dest:
				var eyes: Array = Adventure.spotters(self, c)
				if not eyes.is_empty():
					break
	if enforce:
		sync_move(c)
	if walked.size() > 1:
		# The last move this turn (Ferocious Charger).
		if enforce:
			c.turn.last_move = {"from": walked[0], "to": walked[-1], "ft": (walked.size() - 1) * 5}
		c.facing = [signi(walked[-1].x - walked[-2].x), signi(walked[-1].y - walked[-2].y)]   # an array, not a cell: map shifts leave it alone
		events.append({"t": "move", "cid": c.id, "path": walked})
		if alive(c) and squeezed(c) != was_squeezed:
			if was_squeezed:
				log_line("[color=#888]%s has room again.[/color]" % nm(c))
			else:
				log_line("[color=#888]%s squeezes into the narrow space: moving there costs double, it attacks and makes Dexterity saves at disadvantage, and attacks against it have advantage.[/color]" % nm(c))
		release_broken_grapples()
		check_hiders(c)
	return walked.size() > 1

## Effects with "trail": {dice, type, upcast} burn every creature the bearer moves within 5 ft of,
## once per turn per creature (Ashardalon's Stride).
func _trail_damage(c: Dictionary) -> void:
	for e in c.effects:
		var trl = e.get("trail", null)
		if not trl is Dictionary:
			continue
		if not e.has("trail_hit"):
			e.trail_hit = {}
		var key := "t%d" % int(s.get("turn_serial", 0))
		for o in all_combatants():
			if not alive(o) or o.id == c.id or o.hp <= 0 or not same_space(c, o) or dist(c, o) > 5 or e.trail_hit.get(o.id, "") == key:
				continue
			e.trail_hit[o.id] = key
			var dice: String = str(trl.get("dice", "1d6"))
			if int(e.get("upl", 0)) > 0 and str(trl.get("upcast", "")) != "":
				dice = Dice.add(dice, Dice.times(str(trl.upcast), int(e.upl)))
			log_line("  Flames trail behind %s and lick at %s." % [nm(c), nm(o)])
			apply_damage(o, [{"amount": Dice.roll(dice).total, "type": str(trl.get("type", "fire"))}], c, {"spell": true})

## A grapple ends when the grappler is incapacitated or the two end up out of its reach.
func release_broken_grapples() -> void:
	for o in all_combatants():
		for e in o.effects.duplicate():
			if e.get("cond", "") != "grappled" or not e.has("escape_dc"):
				continue
			var g = C(e.get("src", ""))
			if g.is_empty() or not alive(g) or g.hp <= 0 or is_incapacitated(g) or not same_space(g, o) or dist(g, o) > _reach_of(g):
				o.effects.erase(e)
				log_line("%s is no longer grappled." % nm(o))
				sync_move(o)

func _reach_of(c: Dictionary) -> int:
	var r = 5
	for a in attacks_of(c):
		if a.get("melee", false):
			r = maxi(r, int(a.get("reach", 5)))
	if c.tags.has("long_limbed") and is_turn_of(c):
		r += 5
	return r

# ---------------------------------------------------------------- Echo Knight (2026-12 fighter audit)

## The echoes of Echo Knight `c` still on the map (two with Legion of One).
func echoes_of(c: Dictionary) -> Array:
	return all_combatants().filter(func(o): return o.get("echo", false) and not o.dead and str(o.get("summoner", "")) == str(c.get("id", "?")))

## `c`'s echo ({} if none): the one nearest `at` when it has two.
func echo_of(c: Dictionary, at := Vector2i(-9999, -9999)) -> Dictionary:
	var best: Dictionary = {}
	for o in echoes_of(c):
		if best.is_empty() or (at.x > -9999 and cheb(o.pos, at) < cheb(best.pos, at)):
			best = o
	return best

## `c`'s echo standing in cell `p`, or {}.
func _echo_at(c: Dictionary, p: Vector2i) -> Dictionary:
	for o in echoes_of(c):
		if o.pos == p:
			return o
	return {}

## Attack `t` with `atk` as though `c` stood at `at` (an echo's space). Returns the attack result.
func _attack_from(c: Dictionary, at: Vector2i, t: Dictionary, atk: Dictionary, opts := {}) -> Dictionary:
	var home: Vector2i = c.pos
	c.pos = at
	var r: Dictionary = _attack_with(c, t, atk, opts)
	c.pos = home
	return r

## Whether an echo of `c` has `t` within the reach (melee) or range of `atk`, in line of sight.
func _echo_reach_ok(c: Dictionary, t: Dictionary, atk: Dictionary) -> bool:
	if t.is_empty() or not alive(t):
		return false
	var e: Dictionary = echo_of(c, t.get("pos", c.pos))
	if e.is_empty():
		return false
	var rng: int = int(atk.get("reach", 5)) if atk.get("melee", true) else int(atk.get("long_range", atk.get("range", 0)))
	var home: Vector2i = c.pos
	c.pos = e.pos
	var ok: bool = dist(c, t) <= rng and los(c, t)
	c.pos = home
	return ok

## Manifest Echo: a new echo at `at` (the oldest one goes first, beyond the one or two the knight may keep).
func _manifest_echo(c: Dictionary, at: Vector2i) -> Dictionary:
	var keep: int = 2 if c.features.has("legion_of_one") else 1
	var have: Array = echoes_of(c)
	while have.size() >= keep:
		_vanish(have.pop_front(), "")
	var o: Dictionary = CombatantFactory.echo(new_id("s"), c)
	o.pos = at
	o.name = "%s's Echo" % str(c.name).get_slice(" ", 0)
	if keep > 1 and not have.is_empty():
		o.name += " 2"
	o.turn = new_turn(o)
	s.combatants[o.id] = o
	fx("burst", c.pos, at, "#9aa7c7")
	log_line("%s manifests a shimmering gray echo of themself." % nm(c))
	return o

## The echo vanishes when it ends the knight's turn more than 30 ft away from it.
## Echo Avatar (Echo Knight 7th): while the knight's mind is in the echo, it may roam 1,000 ft away.
func _echo_leash(c: Dictionary) -> void:
	var lim: int = 1000 if has_tag(c, "echo_avatar") else 30
	for o in echoes_of(c):
		if dist(o, c) > lim:
			_vanish(o, "  [color=#c8a0ff]%s is too far from %s and fades.[/color]" % [nm(o), nm(c)])
	if has_tag(c, "echo_avatar") and echoes_of(c).is_empty():
		remove_effects_where(c, func(e): return e.get("tag", "") == "echo_avatar")
		log_line("  %s's mind snaps back into their own body (the echo is gone)." % nm(c))

## Panache (Swashbuckler 9th): the goad ends when the swashbuckler ends its turn more than 60 ft from the creature.
func _panache_leash(c: Dictionary) -> void:
	if not c.get("features", {}).has("panache"):
		return
	for o in all_combatants():
		for e in o.get("effects", []).duplicate():
			if e.get("tag", "") == "panache" and str(e.get("src", "")) == c.id and dist(c, o) > 60:
				o.effects.erase(e)
				log_line("  %s is too far from %s to stay goaded." % [nm(o), nm(c)])

## Skirmisher (Scout 3rd): when an enemy ends its turn within 5 ft of the scout, the scout's reaction moves it up to
## half its speed without provoking opportunity attacks. The game picks the open space farthest from its enemies.
func _skirmisher(c: Dictionary) -> void:
	if not alive(c) or c.hp <= 0:
		return
	for p in enemies_of(c):
		if not p.get("features", {}).has("skirmisher") or not can_react(p) or is_incapacitated(p) or p.hp <= 0 or dist(p, c) > 5:
			continue
		var half: int = eff_speed(p) / 2
		if half < 5:
			continue
		var best: Vector2i = p.pos
		var best_d: int = _nearest_foe_ft(p, p.pos)
		var cells: Dictionary = reachable(p, half)
		for q in cells:
			if cells[q].get("occupied", false) or not creature_at(q, p.id).is_empty():
				continue
			var dq: int = _nearest_foe_ft(p, q)
			if dq > best_d:
				best = q
				best_d = dq
		if best == p.pos:
			continue
		var worth: bool = int(p.hp) < eff_max_hp(p) / 2 or not _best_ranged_weapon(p).is_empty()
		if not fix_use(p, "skirmisher", worth, "%s ends its turn next to %s. Skirmisher: use your reaction to slip %d ft away without provoking?" % [c.name, p.name, half]):
			continue
		use_reaction(p)
		var from: Vector2i = p.pos
		var held = p.turn.get("moved", 0) if p.get("turn", {}) is Dictionary else 0
		move(p, best, true)
		if p.get("turn", {}) is Dictionary:
			p.turn.moved = held
		log_line("  %s skirmishes away from %s (%d ft)." % [nm(p), nm(c), cheb(from, p.pos) * 5])

## How far (ft) the nearest enemy of `c` would be if `c` stood at `q`.
func _nearest_foe_ft(c: Dictionary, q: Vector2i) -> int:
	var best := 9999
	for o in enemies_of(c):
		if alive(o) and o.hp > 0 and o.has("pos"):
			best = mini(best, _dist_from(c, q, o) * 5)
	return best

## Shadow Martyr (Echo Knight 10th): see EngineBase._shadow_martyr. The echo teleports beside the target.
func _shadow_martyr(a: Dictionary, t: Dictionary) -> Dictionary:
	if t.get("echo", false):
		return t
	for k in [t] + allies_of(t, false):
		if not k.get("features", {}).has("shadow_martyr") or not fix_ready(k, "shadow_martyr") or k.id == a.id:
			continue
		if k.id != t.id and not can_see(k, t):
			continue
		var e: Dictionary = echo_of(k, t.pos)
		if e.is_empty():
			continue
		var spot := Vector2i(-1, -1)
		for q in occupied_cells(t):
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
				var p: Vector2i = q + d
				if spot.x < 0 and (p == e.pos or (in_bounds(p) and not blocks_move(p) and creature_at(p).is_empty())):
					spot = p
		if spot.x < 0:
			continue
		var worth: bool = (t.id != k.id and int(t.hp) <= int(t.max_hp) / 2) or (t.id == k.id and int(k.hp) <= int(k.max_hp) / 3)
		if not fix_use(k, "shadow_martyr", worth, "%s is about to attack %s. Shadow Martyr: your echo leaps in the way and takes the attack?" % [a.name, t.name]):
			continue
		spend_res(k, "shadow_martyr")
		use_reaction(k)
		var from: Vector2i = e.pos
		e.pos = spot
		events.append({"t": "teleport", "cid": e.id, "from": from, "to": spot})
		log_line("  %s's echo flashes in front of %s (Shadow Martyr)!" % [nm(k), nm(t)])
		return e
	return t

## Stone Rune (Rune Knight 3rd), once per short rest: a creature the knight can see ends its turn within 30 ft;
## the knight's reaction makes it save (WIS, the rune DC) or be charmed by it for 1 minute: speed 0 and
## incapacitated, in a dreamy stupor. It repeats the save at the end of each of its turns.
func _stone_rune(c: Dictionary) -> void:
	if not alive(c) or c.hp <= 0 or is_incapacitated(c) or "charmed" in c.get("cond_immune", []):
		return
	for p in all_combatants():
		if p.id == c.id or not hostile(p, c) or not fix_ready(p, "stone_rune") or dist(p, c) > 30 or not can_see(p, c) or not conscious(p):
			continue
		if not fix_use(p, "stone_rune", int(c.hp) >= 20, "%s ends its turn within 30 ft of %s. Invoke the Stone Rune (WIS save or charmed, speed 0 and incapacitated for 1 minute)?" % [c.name, p.name]):
			continue
		spend_res(p, "rune_stone")
		use_reaction(p)
		var dc: int = rune_dc(p)
		log_line("%s's Stone Rune glows: %s feels a heavy calm (WIS save, DC %d)." % [nm(p), nm(c), dc])
		if not saving_throw(c, "wis", dc, p, {"magic": true, "cond": "charmed"}):
			add_effect(c, {"name": "Stone Rune Trance", "cond": "charmed", "incap": true, "tag": "stone_trance", "src": p.id, "mods": {"max_speed": 0},
				"rounds": 10, "tick_cid": p.id, "save_ends": {"ability": "wis", "dc": dc}, "dc": dc})
			sync_move(c)
		return

## Rune Knight save DC: 8 + proficiency bonus + Constitution modifier.
func rune_dc(c: Dictionary) -> int:
	return 8 + int(c.get("prof", 2)) + int(c.get("mods", {}).get("con", 0))

## Ferocious Charger (Cavalier 15th): `c` (or the mount it rides) moved at least 10 ft straight toward `t` right
## before this hit.
func _charged_at(c: Dictionary, t: Dictionary) -> bool:
	var lm = c.get("turn", {}).get("last_move", {}) if c.get("turn", {}) is Dictionary else {}
	if c.has("mount") and not mount_of(c).is_empty():
		var mt = mount_of(c).get("turn", {})
		if mt is Dictionary and mt.get("last_move", null) is Dictionary:
			lm = mt.last_move
	if not lm is Dictionary or lm.is_empty() or int(lm.get("ft", 0)) < 10:
		return false
	var from: Vector2i = lm.from
	var to: Vector2i = lm.to
	return (cheb(from, t.pos) - cheb(to, t.pos)) * 5 >= 10

## Whether o gets an opportunity attack when mover steps from `from` to `to` (it leaves o's reach).
## from_alt / to_alt: the mover's height before and after (flying up or down); -1 = where it is now.
func _provokes(o: Dictionary, mover: Dictionary, from: Vector2i, to: Vector2i, from_alt := -1, to_alt := -1) -> bool:
	if not alive(o) or not hostile(o, mover) or not same_space(o, mover):
		return false
	# Flyby (owl): flying out of an enemy's reach provokes nothing.
	if mover.get("tags", {}).has("flyby") and int(mover.get("fly", 0)) > 0:
		return false
	if not (can_react(o) or _vigilant_ready(o)) or (o.kind == "summon" and o.get("cannon", "") != ""):
		return false
	# Panache (Swashbuckler 9th): the goaded creature can't make opportunity attacks against anyone but the swashbuckler.
	for e in o.get("effects", []):
		if e.get("tag", "") == "panache" and str(e.get("src", "")) != str(mover.id):
			return false
	var disengaged: bool = mover.get("turn", {}).get("disengaged", false) or mod_any(mover, "no_provoke")
	if disengaged and not o.get("feats", []).has("sentinel"):
		return false
	if not can_see(o, mover):
		return false
	var reach = _reach_of(o)
	var was_in = false
	var now_in = false
	# Height counts too: a flier up out of reach provokes nothing passing overhead, and flying up out of a
	# foe's reach provokes like walking away from it.
	var z_was: int = z_ft(mover, o, from_alt)
	var z_now: int = z_ft(mover, o, to_alt)
	for p in occupied_cells(o):
		for q in occupied_cells(mover, from):
			if maxi(cheb(p, q) * 5, z_was) <= reach: was_in = true
		for q in occupied_cells(mover, to):
			if maxi(cheb(p, q) * 5, z_now) <= reach: now_in = true
	if not was_in:
		return false
	# Hold the Line (Cavalier 10th): moving 5 ft or more while within the cavalier's reach provokes too.
	if now_in and (not o.get("features", {}).has("hold_the_line") or (from == to and from_alt == to_alt)):
		return false
	if (mover.get("feats", []).has("mobile") or mover.features.has("fancy_footwork")) and o.id in mover.get("turn", {}).get("melee_targets", []):
		return false
	return not best_melee(o).is_empty()

## The creatures that would make an opportunity attack if c walked `path` (cells after its own),
## for the HUD's warning before a move. Each creature is listed once, as it has one reaction.
func opportunity_threats(c: Dictionary, path: Array) -> Array:
	var out: Array = []
	if not s.in_combat or path.is_empty():
		return out
	# In the saddle it is the mount that moves (and the mount that may have Disengaged).
	if c.has("mount") and not steers(c).is_empty():
		c = steers(c)
	var listed := {}
	var from: Vector2i = c.pos
	for p in path:
		var to := Vector2i(Vector2(p))
		for o in all_combatants():
			if not listed.has(o.id) and _provokes(o, c, from, to):
				listed[o.id] = true
				out.append(o)
		from = to
	return out

func _opportunity_attacks(mover: Dictionary, from: Vector2i, to: Vector2i, from_alt := -1, to_alt := -1) -> void:
	# Hidden creatures can still make opportunity attacks, so don't use enemies_of() here.
	for o in all_combatants():
		if not _provokes(o, mover, from, to, from_alt, to_alt):
			continue
		var sentinel: bool = o.get("feats", []).has("sentinel")
		var hold: bool = o.get("features", {}).has("hold_the_line")
		var atk = best_melee(o)
		# Vigilant Defender (Cavalier 18th): a special reaction on each other creature's turn, for this alone.
		if _vigilant_ready(o):
			o.vd_serial = int(s.get("turn_serial", 0))
			log_line("  (%s's Vigilant Defender reaction.)" % nm(o))
		else:
			use_reaction(o)
		log_line("%s makes an [b]opportunity attack[/b] against %s!" % [nm(o), nm(mover)])
		# Boots of Speed: opportunity attacks against the wearer have disadvantage.
		# Escape the Horde (Hunter 7th): opportunity attacks against the ranger have disadvantage too.
		var horde: bool = mover.get("features", {}).has("defensive_tactics") and str(mover.get("choices", {}).get("defensive_tactics", "")) == "escape_the_horde"
		# "If the mount provokes an opportunity attack while you're on it, the attacker can target you or the
		# mount" (PHB p.198): it goes for the rider.
		var victim: Dictionary = mover
		var up: Dictionary = rider_of(mover) if mover.has("rider") else {}
		if not up.is_empty() and alive(up) and hostile(o, up):
			victim = up
			log_line("  %s strikes at the rider." % nm(o))
		var r = _attack_with(o, victim, atk, {"opportunity": true, "adv": -1 if has_tag(mover, "boots_of_speed") or horde else 0})
		if r.get("hit", false) and (sentinel or hold) and victim.get("turn", {}) is Dictionary and not victim.turn.is_empty():
			victim.turn.speed_zero = true
			log_line("  %s's %s stops %s in place (speed 0 this turn)." % [nm(o), "Sentinel" if sentinel else "Hold the Line", nm(victim)])
		if not alive(mover) or mover.hp <= 0:
			return
		if r.get("hit", false) and o.get("features", {}).has("relentless_avenger"):
			_relentless_avenger(o, mover, to)
	_echo_opportunity(mover, from, to)

## Vigilant Defender (Cavalier 18th): on every creature's turn but its own, the cavalier has a special reaction
## for an opportunity attack. Spent first, so its normal reaction stays free.
func _vigilant_ready(o: Dictionary) -> bool:
	return o.get("features", {}).has("vigilant_defender") and s.in_combat and not is_turn_of(o) and conscious(o) \
		and int(o.get("vd_serial", -1)) != int(s.get("turn_serial", 0))

## Manifest Echo (Echo Knight 3rd): a creature the knight can see moves out of 5 ft of its echo; the knight's
## reaction makes an opportunity attack against it as if from the echo's space.
func _echo_opportunity(mover: Dictionary, from: Vector2i, to: Vector2i) -> void:
	for e in all_combatants():
		if not e.get("echo", false) or e.dead or not alive(mover) or mover.hp <= 0:
			continue
		var k: Dictionary = C(str(e.get("summoner", "")))
		if k.is_empty() or k.id == mover.id or not conscious(k) or not hostile(k, mover) or not can_react(k) or not can_see(k, mover):
			continue
		if mover.get("turn", {}).get("disengaged", false) or mod_any(mover, "no_provoke"):
			continue
		var was := false
		var now := false
		for q in occupied_cells(mover, from):
			if cheb(e.pos, q) <= 1: was = true
		for q in occupied_cells(mover, to):
			if cheb(e.pos, q) <= 1: now = true
		if not was or now:
			continue
		var atk: Dictionary = best_melee(k)
		if atk.is_empty():
			continue
		use_reaction(k)
		log_line("%s strikes at %s from its echo ([b]opportunity attack[/b])!" % [nm(k), nm(mover)])
		_attack_from(k, e.pos, mover, atk, {"opportunity": true})

## Relentless Avenger (Oath of Vengeance 7th): after hitting with an opportunity attack, the paladin moves up to
## half its speed as part of the same reaction, without provoking opportunity attacks: towards the space the
## fleeing creature is stepping into, ending as close to it as it can.
func _relentless_avenger(p: Dictionary, mover: Dictionary, to: Vector2i) -> void:
	if not alive(p) or p.hp <= 0 or is_incapacitated(p):
		return
	var half: int = eff_speed(p) / 2
	if half < 5:
		return
	var reach: Dictionary = reachable(p, half)
	var best: Vector2i = p.pos
	var best_d: int = cheb(p.pos, to)
	var best_cost: int = 0
	for q in reach:
		if reach[q].get("occupied", false) or q == to:
			continue
		var d: int = cheb(q, to)
		var cost: int = int(reach[q].get("cost", 0))
		if d < best_d or (d == best_d and cost < best_cost):
			best = q
			best_d = d
			best_cost = cost
	if best == p.pos:
		return
	if not fix_use(p, "relentless_avenger", true, "Your opportunity attack hit %s. Follow it with Relentless Avenger (up to %d ft, no opportunity attacks)?" % [mover.name, half]):
		return
	log_line("  %s pursues %s relentlessly." % [nm(p), nm(mover)])
	move(p, best, true)

func best_melee(c: Dictionary) -> Dictionary:
	var best = {}
	var best_v = -1.0
	for a in attacks_of(c):
		if a.get("melee", false) and a.get("cost", "attack") != "bonus":
			var v = 0.0
			for d in a.damage:
				v += Dice.average(d.dice)
			if v > best_v:
				best_v = v
				best = a
	return best

## A creature shoved, pulled or thrown onto an armed trap sets it off, which ends the forced move. Returns true
## when a trap went off.
func _forced_trap(t: Dictionary) -> bool:
	for q in occupied_cells(t):
		var trp: Dictionary = MapObjects.trap_at(s, q)
		if not trp.is_empty() and MapObjects.catches(self, trp, t):
			MapObjects.spring(self, trp, t)
			return true
	return false

func push_creature(t: Dictionary, from: Vector2, ft: int) -> void:
	var dir = (center_of(t) - from).normalized()
	if dir == Vector2.ZERO:
		return
	var steps = ft / 5
	var moved = false
	# Saddle of the Cavalier (armory chat 17): a conscious rider can't be shoved out of it.
	if t.has("mount") and Inventory.FN.cavalier(self, mount_of(t), t):
		return
	# Knocked out of the saddle: the first 5 ft take the rider off its mount.
	if _thrown_from_saddle(t, Vector2i((center_of(t) + dir * 2.0).floor())):
		steps -= 1
	var start: Vector2i = t.pos
	for i in steps:
		var nxt = Vector2i((center_of(t) - Vector2(0.5, 0.5) + dir).round())
		var ok = true
		for oc in occupied_cells(t, nxt):
			if blocks_move(oc) or not creature_at(oc, t.id).is_empty():
				ok = false
		if not ok:
			break
		t.pos = nxt
		moved = true
		if _forced_trap(t):
			break
	if moved:
		events.append({"t": "move", "cid": t.id, "path": [t.pos]})
		log_line("  %s is pushed back." % nm(t))
		release_broken_grapples()
		_zone_enter(t, start, t.pos)
		_mount_jolted(t)

func teleport(c: Dictionary, dest: Vector2i) -> bool:
	# Dimensional Shackles (armory chat 12): no teleporting while they hold.
	if WT.shackled(c):
		log_line("  [color=#aaaaaa]The dimensional shackles hold %s in place: it can't teleport.[/color]" % nm(c))
		return false
	# A rider that teleports leaves its mount behind; a mount that does takes its rider along.
	if c.has("mount") and not mount_of(c).is_empty():
		_leave_saddle(c)
	for oc in occupied_cells(c, dest):
		if blocks_move(oc) or not creature_at(oc, c.id).is_empty():
			return false
	var from: Vector2i = c.pos
	c.pos = dest
	_carry_rider(c)
	events.append({"t": "teleport", "cid": c.id, "from": from, "to": dest})
	fx("burst", from, dest, "#b38cff")
	release_broken_grapples()
	_zone_enter(c, from, dest)
	check_hiders(c)
	return true

# ================================================================ action lists

func attacks_of(c: Dictionary) -> Array:
	# A familiar can't attack (it can still Help, Dash, Dodge, Hide and carry a touch spell).
	if c.get("no_attack", false):
		return []
	# A Symbol of Hopelessness: no attacks for a minute (armory chat 3). Gaseous Form (a potion): no attacks.
	if mod_any(c, "hopeless") or has_tag(c, "gaseous"):
		return []
	if not c.form.is_empty():
		# Primal Strike (Moon 6th): attacks in beast form count as magical.
		if c.features.has("primal_strike"):
			for fa in c.form.attacks:
				fa.magic = true
		return c.form.attacks
	var out: Array = c.attacks.duplicate()
	# Shillelagh swaps club/quarterstaff to the spellcasting stat and a d8.
	if has_tag(c, "shillelagh"):
		var e = caster_entry(c, "druid")
		var m: int = int(e.get("mod", 0))
		var outs: Array = []
		for a in out:
			if a.get("weapon", "") in ["club", "quarterstaff"]:
				var b: Dictionary = a.duplicate(true)
				b.to_hit = m + int(c.prof)
				b.damage = [{"dice": "1d8+%d" % m, "type": "bludgeoning"}]
				b.magic = true
				b.name += " (Shillelagh)"
				outs.append(b)
			else:
				outs.append(a)
		out = outs
	# Arms of the Astral Self (Astral Self 3rd): unarmed strikes use WIS if higher, reach 5 ft further and deal force
	# damage. Body of the Astral Self (17th): once a turn the arms deal an extra martial arts die (Empowered Arms).
	if has_tag(c, "astral_arms"):
		var outs2: Array = []
		for a in out:
			if a.get("unarmed", false):
				var b: Dictionary = a.duplicate(true)
				var ab: String = "wis" if int(c.mods.wis) > int(c.mods[str(a.ability)]) else str(a.ability)
				var m: int = int(c.mods[ab])
				b.ability = ab
				b.to_hit = m + int(c.prof)
				b.damage = [{"dice": Dice.add(str(a.die), str(m)), "type": "force"}]
				b.reach = int(a.reach) + 5
				b.magic = true
				b.name = "Astral Arms"
				b.astral = true
				outs2.append(b)
			else:
				outs2.append(a)
		out = outs2
	# Eldritch Claw Tattoo (Tasha): unarmed strikes are magical +1, with 15 ft of reach while empowered.
	if c.get("tags", {}).has("eldritch_claw"):
		var outs5: Array = []
		for a in out:
			outs5.append(Inventory.TC.claw_attack(self, c, a))
		out = outs5
	# One with the Blade (Kensei 6th): attacks with kensei weapons count as magical. Sharpen the Blade (11th): the
	# sharpened kensei weapon gets +1 to +3 to attack and damage, unless it already has a bonus.
	if c.features.has("one_with_the_blade") or has_tag(c, "sharpen_the_blade"):
		var sharp: Dictionary = {}
		for e in c.effects:
			if e.get("tag", "") == "sharpen_the_blade":
				sharp = e
		var outs4: Array = []
		for a in out:
			if not a.get("kensei", false):
				outs4.append(a)
				continue
			var b: Dictionary = a.duplicate(true)
			if c.features.has("one_with_the_blade"):
				b.magic = true
			if not sharp.is_empty() and str(sharp.get("weapon", "")) == str(a.get("weapon", "")) and int(a.get("wb", 0)) <= 0 and not b.damage.is_empty():
				var sb: int = int(sharp.get("bonus", 1))
				b.to_hit = int(b.to_hit) + sb
				b.damage[0].dice = Dice.add(str(b.damage[0].dice), str(sb))
				b.magic = true
				b.name = "%s (sharpened +%d)" % [str(a.name), sb]
			outs4.append(b)
		out = outs4
	# Runic Juggernaut (Rune Knight 18th): Giant's Might adds 5 ft to the fighter's reach.
	if has_tag(c, "giants_might") and c.features.has("runic_juggernaut"):
		var outs3: Array = []
		for a in out:
			if a.get("melee", false):
				var b: Dictionary = a.duplicate(true)
				b.reach = int(a.get("reach", 5)) + 5
				outs3.append(b)
			else:
				outs3.append(a)
		out = outs3
	out.append_array(_extra_attacks(c))
	return out

## Attacks that come with an effect. Form of the Beast (Beast barbarian 3rd), while raging: a bite (1d8; once a
## turn a hit heals PB while below half HP), claws (1d6; once a turn an extra claw attack) or a tail (1d8, reach
## 10 ft). Bestial Soul (6th) makes them magical.
func _extra_attacks(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.effects:
		if e.get("tag", "") != "beast_form" or not has_tag(c, "rage"):
			continue
		var m: int = int(c.mods.str)
		var kinds := {"bite": ["Bite", "1d8", "piercing", 5], "claws": ["Claws", "1d6", "slashing", 5], "tail": ["Tail", "1d8", "piercing", 10]}
		var k: Array = kinds.get(str(e.get("kind", "bite")), kinds.bite)
		out.append({"id": "beast_" + str(e.get("kind", "bite")), "name": k[0], "weapon": "", "melee": true, "ability": "str",
			"to_hit": m + int(c.prof), "damage": [{"dice": Dice.add(str(k[1]), str(m)), "type": k[2]}], "die": k[1],
			"reach": int(k[3]), "range": 0, "long_range": 0, "props": [], "magic": c.features.has("bestial_soul"), "beast": str(e.get("kind", "bite"))})
	return out

func can_pay(c: Dictionary, cost: String) -> bool:
	# Legendary actions: during other creatures' turns, while points are left (each action checks its own cost).
	if cost == "legendary":
		return s.in_combat and not is_turn_of(c) and int(c.get("legendary", {}).get("left", 0)) > 0
	if not s.in_combat:
		return cost != "reaction"
	if not is_turn_of(c):
		return false
	var t: Dictionary = c.turn
	match cost:
		"action": return int(t.action) > 0
		"attack": return int(t.attacks) > 0 or int(t.action) > 0 or _haste_ready(c)
		"haste": return _haste_ready(c)
		"bonus": return int(t.bonus) > 0
		"free": return true
	return false

## Haste's extra action: one weapon attack, Dash, Disengage, Hide or Use an Object.
func _haste_ready(c: Dictionary) -> bool:
	return int(c.turn.get("haste_action", 0)) > 0 and has_tag(c, "haste")

## Why a spell with this casting cost can't be cast now ("" if it can).
## Rule: after a bonus-action spell, the only other spell you can cast that turn is a cantrip
## with a casting time of 1 action, and the reverse holds too.
func spell_block_reason(c: Dictionary, cost: String, level: int) -> String:
	if not s.in_combat or not is_turn_of(c):
		return ""
	var t: Dictionary = c.turn
	match cost:
		"bonus":
			if t.get("cast_bonus", false):
				return "Already cast a bonus-action spell"
			if t.get("cast_leveled_action", false):
				return "After a leveled spell, no bonus-action spells"
		"action":
			if t.get("cast_bonus", false) and level > 0:
				return "After a bonus-action spell, only cantrips"
	return ""

func pay(c: Dictionary, cost: String, sustaining := false) -> void:
	if not s.in_combat:
		return
	var t: Dictionary = c.turn
	# Fast Hands / Mage Hand Legerdemain: an object action done with the bonus action.
	if cost == "action" and t.get("fast_hands_pay", false):
		t.erase("fast_hands_pay")
		t.bonus -= 1
		return
	match cost:
		"action":
			if int(t.action) > 0:
				t.action -= 1
				if not sustaining:
					_action_spent_elsewhere(c)
			else:
				t.haste_action = 0
		"bonus":
			t.bonus -= 1
		"haste":
			t.haste_action = 0
		"attack":
			if int(t.attacks) > 0:
				t.attacks -= 1
			elif int(t.action) > 0:
				t.action -= 1
				_action_spent_elsewhere(c)
				t.attacked = true
				var n: int = int(c.vals.get("attacks", 1)) if c.form.is_empty() else 1
				if c.form.is_empty() and c.features.has("extra_attack") and c.class_levels.get("druid", 0) > 0:
					n = int(c.vals.get("attacks", 1))
				if t.get("ambush", false):
					n += 1
					t.ambush_extra = true
				# Invincible Conqueror: one additional attack as part of the Attack action.
				if has_tag(c, "invincible_conqueror"):
					n += 1
				# Astral Barrage (Awakened Astral Self, Astral Self 17th): Extra Attack makes three attacks.
				if has_tag(c, "awakened_astral") and n == 2:
					n = 3
				t.attacks = n - 1
			else:
				t.haste_action = 0
				t.attacked = true

## Witch Bolt: on a later turn, spending your action on anything but the bolt ends the spell.
func _action_spent_elsewhere(c: Dictionary) -> void:
	var su: Dictionary = c.conc.get("sustain", {}) if c.get("conc", null) is Dictionary else {}
	if su.is_empty() or int(su.get("cast_serial", -1)) == int(c.get("turn", {}).get("serial", -2)):
		return
	var sp = Data.spell(su.get("spell", ""))
	var data = sp.get("combat", {}).get("sustain", {}) if sp.get("combat", null) is Dictionary else {}
	if data is Dictionary and data.get("ends_on_other_action", false):
		log_line("%s turns its action elsewhere: %s ends." % [nm(c), sp.get("name", "the spell")])
		end_concentration(c, true)

func _act(id: String, name: String, kind: String, cost: String, target: String, rng: int, desc: String, extra := {}) -> Dictionary:
	var a = {"id": id, "name": name, "kind": kind, "cost": cost, "target": target, "range": rng, "desc": desc, "enabled": true, "reason": "", "cat": extra.get("cat", kind)}
	a.merge(extra, true)
	return a

func get_actions(c: Dictionary) -> Array:
	var out: Array = []
	if c.is_empty() or not alive(c):
		return out
	if c.hp <= 0:
		# A dying character can still choose to spend Inspiration on its next death save.
		if c.get("inspiration", false) and c.get("kind", "") == "pc" and not c.get("death", {}).get("dead", false):
			out.append(_act("tog:use_insp", "Use Inspiration", "toggle", "free", "self", 0,
				"You have Inspiration. Switch this on to roll your next death saving throw with advantage.",
				{"cat": "toggle", "key": "use_insp", "on": _truthy(c.get("toggles", {}).get("use_insp", false)), "value_text": ""}))
		return out
	# Shell Defense (tortle): inside the shell the only action is a bonus action to come out.
	if has_tag(c, "shell_defense"):
		var em = _act("emerge_shell", "Emerge from Shell", "feature", "bonus", "self", 0, "Come out of your shell.", {"cat": "feature"})
		out.append(em)
		return out
	var inc = is_incapacitated(c)
	var t: Dictionary = c.get("turn", {})
	# --- weapon / natural attacks
	for atk in attacks_of(c):
		var cost: String = atk.get("cost", "attack")
		var rng: int = int(atk.reach) if atk.melee else int(atk.get("long_range", 0) if int(atk.get("long_range", 0)) > 0 else atk.get("range", 0))
		if atk.melee and c.tags.has("long_limbed"): rng += 5
		var a = _act("atk:" + atk.id, atk.name, "weapon", cost, "enemy", rng, _weapon_desc(atk), {"atk": atk, "cat": "attack"})
		if cost == "bonus" and not t.get("attacked", false) and s.in_combat and not atk.get("free_bonus", false):
			a.enabled = false
			a.reason = "Take the Attack action first"
		if int(atk.get("recharge", 0)) > 0 and not c.recharge.get(atk.name, true):
			a.enabled = false
			a.reason = "Recharging"
		if Inventory.sword_airborne(c, atk):
			a.enabled = false
			a.reason = "The sword is dancing (catch it first)"
		# Bows, crossbows, slings and blowguns shoot one piece of ammunition each (Inventory): the plain shot,
		# plus one action per kind of magic or silvered ammunition carried.
		out.append_array(Inventory.ammo_actions(self, c, a))
	# Manifest Echo (Echo Knight 3rd): attacks of the Attack action can come from the echo's space.
	if not echoes_of(c).is_empty():
		for atk in attacks_of(c):
			if str(atk.get("cost", "attack")) != "attack":
				continue
			var ea = _act("echo:" + str(atk.id), "%s (from echo)" % atk.name, "weapon", "attack", "enemy", 5000, _weapon_desc(atk) + " Strikes from your echo's space.", {"atk": atk, "cat": "attack", "from_echo": true})
			out.append(ea)
	# --- monster special actions
	var macts: Array = c.form.get("mactions", []) if not c.form.is_empty() else c.mactions
	for m in macts:
		out.append(_monster_action(c, m, "action"))
	if c.form.is_empty():
		for m in c.bonus_actions:
			if m.get("kind", "") in ["melee", "ranged"]:
				var atk2 = {"id": m.id, "name": m.name, "melee": m.kind == "melee", "to_hit": int(m.get("to_hit", 0)), "damage": m.get("damage", []), "reach": int(m.get("reach", 5)), "range": int(m.get("range", 0)), "long_range": int(m.get("long_range", 0)), "on_hit": m.get("on_hit", {}), "props": [], "monster": true}
				out.append(_act("atk:" + m.id, m.name, "weapon", "bonus", "enemy", int(atk2.reach) if atk2.melee else int(atk2.range), _weapon_desc(atk2), {"atk": atk2, "cat": "attack", "bonus_free": true}))
			else:
				out.append(_monster_action(c, m, "bonus"))
	# --- spells
	if c.form.is_empty() or c.class_levels.get("druid", 0) >= 18:
		out.append_array(_spell_actions(c))
	# --- class / race features
	out.append_array(_feature_actions(c))
	# --- familiars, steeds and other summons: dismiss and recall; riding: mount, dismount, the mount's action
	out.append_array(_companion_actions(c))
	out.append_array(_pact_actions(c))
	out.append_array(_legendary_actions(c))
	out.append_array(_mount_actions(c))
	# --- basic actions
	# With the regular action spent, Haste's extra action can still Dash, Disengage or Hide.
	var lim: String = "haste" if s.in_combat and int(t.get("action", 0)) <= 0 and _haste_ready(c) else "action"
	out.append(_act("dash", "Dash", "basic", lim, "self", 0, "Gain extra movement equal to your speed this turn.", {"cat": "basic"}))
	out.append(_act("disengage", "Disengage", "basic", lim, "self", 0, "Your movement doesn't provoke opportunity attacks this turn.", {"cat": "basic"}))
	out.append(_act("dodge", "Dodge", "basic", "action", "self", 0, "Attacks against you have disadvantage and you have advantage on DEX saves until your next turn.", {"cat": "basic"}))
	out.append(_act("help", "Help", "basic", "action", "enemy", 5, "Distract an adjacent enemy: the next ally attack against it has advantage.", {"cat": "basic"}))
	# Help with a task (PHB p.175, 192): out of a fight it costs nothing and lasts until the check is made.
	out.append(_act("help_check", "Help (check)", "basic", "action", "ally_other", 5,
		"Help an ally within 5 ft with a task: its next ability check has advantage%s." % (" (made before your next turn)" if s.in_combat else ""), {"cat": "basic"}))
	out.append(_act("hide", "Hide", "basic", lim, "self", 0, "Out of every enemy's clear sight (heavily obscured, three-quarters cover or more, or out of view), make a Stealth check against their passive Perception to become hidden. The roll stands until you're found.", {"cat": "basic"}))
	# Taking your time (DMG p.237, Multiple Ability Checks): out of a fight, with nobody watching, ten times the
	# time (a minute) succeeds as well as a try can, so the Stealth total counts the d20 as a 20.
	if not s.in_combat:
		out.append(_act("hide_careful", "Hide carefully (1 min)", "basic", "action", "self", 0,
			"The whole party, summons and companions included, takes a minute to find the best spots: each Stealth total counts the d20 as a 20 (yours is %d), as if every one tried until it came up. Only out of a fight; anyone an enemy is watching, or who has nowhere to hide, stays as they are. The minute passes on the clock." % careful_hide_total(c), {"cat": "basic"}))
	# Ready (PHB p.193): an attack or a spell held back until a trigger, answered with the reaction.
	out.append(_ready_action(c, out))
	# Guidance added by hand to the check just made (with the question switched off, roll until a good one).
	if can_guide_last(c):
		out.append(_act("use_guidance", "Use Guidance", "basic", "free", "self", 0,
			"Add Guidance (+1d4) to your last check (%s %d). The cantrip ends. A Hide is settled again with the new total." % [str(c.last_check.label), int(c.last_check.total)],
			{"cat": "basic"}))
	# Stabilize (PHB p.197): an action and a DC 10 Wisdom (Medicine) check on a dying creature within reach.
	# Listed only while someone is dying, so the bar isn't cluttered the rest of the time.
	if all_combatants().any(func(o): return dying(o) and o.id != c.id):
		out.append(_act("stabilize", "Stabilize", "basic", "action", "ally", 5,
			"First aid on a dying creature within 5 ft: a DC 10 Wisdom (Medicine) check (%s). On a success it is stable and stops making death saves. No healing spell or kit needed." % Rules.fmt_mod(skill_bonus(c, "medicine")),
			{"cat": "basic"}))
	if has_cond(c, "prone"):
		var st = _act("stand", "Stand Up", "basic", "free", "self", 0, "Spend half your speed (%d ft) to stand up from prone." % stand_cost(c), {"cat": "basic"})
		if s.in_combat and not can_stand(c):
			st.enabled = false
			st.reason = "Not enough movement (needs %d ft)" % stand_cost(c) if eff_speed(c) > 0 else "Your speed is 0"
		out.append(st)
	elif c.hp > 0:
		# Dropping prone (PHB p.190-191): costs no speed and no action, any time on your turn.
		var dp = _act("drop_prone", "Drop Prone", "basic", "free", "self", 0,
			"Drop prone for free (no speed used). Ranged attacks against you have disadvantage and melee attacks from within 5 ft have advantage. Standing up again costs half your speed (%d ft)." % stand_cost(c),
			{"cat": "basic"})
		if c.has("mount"):
			dp.enabled = false
			dp.reason = "Dismount first"
		elif in_rope(c):
			dp.enabled = false
			dp.reason = "Drop out of the Rope Trick first"
		# Up in the air (PHB p.191): magic or hovering keeps you there; on wings alone you drop.
		if alt(c) > 0:
			dp.desc += " You are %d ft up: %s" % [alt(c), "magic (or hovering) holds you aloft, so you stay where you are." if held_aloft(c) else "nothing holds you aloft but your wings, so you will fall!"]
		out.append(dp)
	# Flying up and down (PHB p.191).
	if not in_rope(c):
		var fa: Dictionary = _fly_alt_action(c)
		if not fa.is_empty():
			out.append(fa)
	# Rope Trick: the entrance stays open, so creatures climb in and drop out as they like.
	if in_rope(c):
		out.append(_act("rope_out", "Drop Down", "basic", "free", "self", 0, "Drop out of the Rope Trick space to the ground under the rope (no movement cost; moving does it too). Attacks and spells can't cross the entrance, so come out to use them.", {"cat": "basic"}))
	else:
		var rope = rope_for(c)
		if not rope.is_empty():
			var ra = _act("rope_in", "Climb Rope", "basic", "free", "self", 0, "Spend %d ft of movement to climb into the Rope Trick space (from within 5 ft of the rope). Inside you can't be seen, targeted or caught in areas, and can't attack or cast out." % rope_climb_cost(c), {"cat": "basic"})
			var why: String = rope_block_reason(c, rope)
			if why != "":
				ra.enabled = false
				ra.reason = why
			out.append(ra)
	var grab = escape_effect(c)
	if not grab.is_empty():
		var label = "Escape Grapple" if grab.get("cond", "") == "grappled" else "Break Free"
		var skills: Array = []
		for ab in _escape_abilities(grab):
			skills.append(_escape_label(ab))
		var against: String = "DC %d" % int(grab.get("escape_dc", 10))
		if grab.get("escape_contest", false):
			against = "%s's Athletics" % nm(C(str(grab.get("src", ""))))
		out.append(_act("escape", label, "basic", "action", "self", 0, "%s check against %s to break free of %s." % [" or ".join(skills), against, grab.get("name", "the hold")], {"cat": "basic"}))
	# Grapple and Shove (PHB p.195): each replaces one attack of the Attack action. Target within
	# reach and no more than one size larger; your Athletics against its Athletics or Acrobatics.
	var reach: int = _reach_of(c)
	out.append(_act("grapple", "Grapple", "basic", "attack", "creature", reach, "Replaces one attack: Athletics contest against the target's Athletics or Acrobatics. On a win it is grappled (speed 0) until it escapes or you let go. Target no more than one size larger than you.", {"cat": "basic"}))
	out.append(_act("shove_prone", "Shove (Prone)", "basic", "attack", "creature", reach, "Replaces one attack: Athletics contest against the target's Athletics or Acrobatics. On a win it is knocked prone. Target no more than one size larger than you.", {"cat": "basic", "base": "shove", "shove": "prone"}))
	out.append(_act("shove_push", "Shove (Push)", "basic", "attack", "creature", reach, "Replaces one attack: Athletics contest against the target's Athletics or Acrobatics. On a win it is pushed 5 ft away from you. Target no more than one size larger than you.", {"cat": "basic", "base": "shove", "shove": "push"}))
	if not grappled_by(c).is_empty():
		out.append(_act("release", "Release Grapple", "basic", "free", "self", 0, "Let go of every creature you are grappling (no action needed).", {"cat": "basic"}))
	if c.features.has("cunning_action") or c.tags.has("nimble_escape"):
		out.append(_act("b_dash", "Cunning Dash", "basic", "bonus", "self", 0, "Dash as a bonus action.", {"cat": "basic", "base": "dash"}))
		out.append(_act("b_disengage", "Cunning Disengage", "basic", "bonus", "self", 0, "Disengage as a bonus action.", {"cat": "basic", "base": "disengage"}))
		out.append(_act("b_hide", "Cunning Hide", "basic", "bonus", "self", 0, "Hide as a bonus action.", {"cat": "basic", "base": "hide"}))
	elif c.features.has("vanish"):
		out.append(_act("b_hide", "Vanish (Hide)", "basic", "bonus", "self", 0, "Hide as a bonus action (Vanish).", {"cat": "basic", "base": "hide"}))
	if c.tags.has("aggressive"):
		out.append(_act("b_dash", "Aggressive", "basic", "bonus", "self", 0, "Bonus action: move up to your speed toward an enemy.", {"cat": "basic", "base": "dash"}))
	if has_tag(c, "expeditious_retreat") and not (c.features.has("cunning_action") or c.tags.has("nimble_escape")):
		out.append(_act("er_dash", "Expeditious Dash", "basic", "bonus", "self", 0, "Dash as a bonus action (Expeditious Retreat).", {"cat": "basic", "base": "dash"}))
	# --- hit dice, after a short rest (until the next fight or long rest): one die per click.
	if c.get("hd_window", false) and not s.in_combat:
		var left: Dictionary = hit_dice_left(c)
		var sizes: Array = left.keys()
		sizes.sort_custom(func(x, y): return int(x) > int(y))
		var hurt: bool = c.hp < eff_max_hp(c)
		for k in sizes:
			if int(left[k]) <= 0:
				continue
			var hd = _act("hit_die_%s" % k, "Spend Hit Die (d%s)" % k, "basic", "free", "self", 0, "Short rest: roll a d%s + CON modifier (%s) and regain that many hit points. %d d%s left." % [k, Rules.fmt_mod(int(c.mods.get("con", 0))), int(left[k]), k], {"cat": "basic", "base": "hit_die", "die": int(k)})
			if not hurt:
				hd.enabled = false
				hd.reason = "Already at full HP"
			out.append(hd)
	# --- objects on the map: break, pick up, open, potions (MapObjects)
	var obj_acts: Array = MapObjects.actions(self, c)
	out.append_array(obj_acts)
	out.append_array(_quick_hands(c, obj_acts))
	# --- toggles
	out.append_array(_toggle_actions(c))
	# A Beast Master's companion waits for its ranger's word before it attacks, Dashes, Disengages or Helps.
	_gate_beast_companion(c, out)
	# Hiding needs somewhere to hide, and one roll stands (PHB p.177).
	var hb: String = ""
	for a in out:
		if a.enabled and str(a.get("base", a.id)) == "hide":
			if hb == "":
				hb = hide_block(c) + " "
			if hb != " ":
				a.enabled = false
				a.reason = hb.strip_edges()
	for a in out:
		if a.enabled and str(a.id) == "hide_careful":
			var cb: String = careful_hide_block(c)
			if cb != "" and not careful_hide_group(c).go.is_empty():
				cb = ""   # you can't do better, but someone in the party can
			if cb != "":
				a.enabled = false
				a.reason = cb
	# Economy & incapacitation. An incapacitated creature can't take actions, bonus actions or
	# reactions, free features included; it can still stand up if it has the movement.
	for a in out:
		if inc and a.kind != "toggle" and a.id != "stand":
			a.enabled = false
			a.reason = "Incapacitated"
		elif a.enabled and not can_pay(c, a.cost) and a.kind != "toggle":
			a.enabled = false
			a.reason = "Not your turn" if s.in_combat and not is_turn_of(c) else "No %s left" % {"attack": "attacks/actions", "haste": "Haste action"}.get(a.cost, a.cost)
	return out

## Bonus-action copies of object actions (key "fast_hands": the action they stand for; CombatEngine._execute runs it
## and pay() charges the bonus action instead):
##   Fast Hands (Thief 3rd): disarm a trap or pick a lock with thieves' tools, or Use an Object (a door, a chest, a
##   healer's kit, a flask of acid or alchemist's fire; not a magic item such as a potion), as a bonus action.
##   Mage Hand Legerdemain (Arcane Trickster 3rd): the invisible hand picks a lock or disarms a trap up to 30 ft away.
func _quick_hands(c: Dictionary, objs: Array) -> Array:
	var out: Array = []
	var f: Dictionary = c.get("features", {})
	if not s.in_combat or not (f.has("fast_hands") or f.has("mage_hand_legerdemain")):
		return out
	for a in objs:
		if str(a.get("cost", "")) != "action":
			continue
		var id := str(a.id)
		var usable := id in ["obj_disarm", "obj_picklock", "obj_door", "obj_open", "obj_lift", "obj_stow", "obj_stow_held"] or id.begins_with("inv:kit:")
		if id.begins_with("inv:throw:"):
			usable = not Inventory.is_magic(Inventory.def(Inventory.find(c, str(a.get("uid", "")))))
		if f.has("fast_hands") and usable:
			var fh: Dictionary = a.duplicate(true)
			fh.id = "fh:" + id
			fh.name = "Fast Hands: " + str(a.name)
			fh.cost = "bonus"
			fh.fast_hands = id
			out.append(fh)
		if f.has("mage_hand_legerdemain") and id in ["obj_disarm", "obj_picklock"]:
			var mh: Dictionary = a.duplicate(true)
			mh.id = "mh:" + id
			mh.name = "Mage Hand: " + str(a.name)
			mh.cost = "bonus"
			mh.range = 30
			mh.fast_hands = id
			mh.desc = "Your invisible spectral hand does it, up to 30 ft away (Mage Hand Legerdemain). " + str(a.get("desc", ""))
			out.append(mh)
	return out

const ESCAPE_SKILL := {"str": "athletics", "dex": "acrobatics"}

## The hold on `c` that an action can break (a grapple, a restraint such as Web, or another effect
## you shake off with a check, like Wrathful Smite's fear), or {}.
## Restraints come first: tearing free of a web is what gives a creature its speed back.
func escape_effect(c: Dictionary) -> Dictionary:
	var grab = {}
	var other = {}
	for e in c.effects:
		if not e.has("escape_dc"):
			continue
		if e.get("cond", "") == "restrained":
			return e
		if e.get("cond", "") == "grappled":
			if grab.is_empty():
				grab = e
		elif other.is_empty():
			other = e
	return grab if not grab.is_empty() else other

## Abilities whose check (or matching skill) can break `e`. Grapples allow Athletics or Acrobatics.
func _escape_abilities(e: Dictionary) -> Array:
	var out: Array = []
	for ab in e.get("escape_with", ["str", "dex"]):
		if ab in ["str", "dex", "con", "int", "wis", "cha"]:
			out.append(ab)
	return out if not out.is_empty() else ["str"]

## Check bonus and label for an escape with ability `ab`: Athletics / Acrobatics for STR / DEX, a plain check otherwise.
func _escape_bonus(c: Dictionary, ab: String) -> int:
	return skill_bonus(c, ESCAPE_SKILL[ab]) if ESCAPE_SKILL.has(ab) else ability_mod(c, ab)

func _escape_label(ab: String) -> String:
	return ESCAPE_SKILL[ab].capitalize() if ESCAPE_SKILL.has(ab) else ab.to_upper()

## Creatures `c` is holding in a grapple it can let go of.
func grappled_by(c: Dictionary) -> Array:
	var out: Array = []
	for o in all_combatants():
		for e in o.effects:
			if e.get("cond", "") == "grappled" and e.has("escape_dc") and str(e.get("src", "")) == str(c.id):
				out.append(o)
				break
	return out

## An ability check with `ab`'s skill (Athletics / Acrobatics for STR / DEX) for a grapple, shove or escape.
## `vs` is the total to beat when the other side has already rolled (-1 if not), so a bonus die is only
## spent automatically when it could matter. Returns {"total", "text"}.
func skill_check(c: Dictionary, ab: String, vs := -1) -> Dictionary:
	var o := {"label": _escape_label(ab), "log": false}
	if ESCAPE_SKILL.has(ab):
		o.skill = ESCAPE_SKILL[ab]
	else:
		o.ability = ab
	if vs >= 0:
		o.vs = vs
	var r := ability_check(c, o)
	return {"total": int(r.total), "text": "%s %d" % [_escape_label(ab), int(r.total)]}

## Reliable Talent (rogue 11th): a check that adds the rogue's proficiency treats a d20 roll of 9 or lower as a 10.
func _reliable(c: Dictionary, skill: String, r: Dictionary) -> void:
	if not c.get("features", {}).has("reliable_talent") or int(r.roll) >= 10:
		return
	if skill_proficient(c, skill):
		r.roll = 10
		r.rolls = [10]

## A Dexterity (Stealth) check to hide. Armor with a Stealth penalty (padded, scale, half plate, heavy armor;
## not mithral) gives disadvantage; Boots or a Cloak of Elvenkind give advantage (they cancel out, PHB p.173).
## Poison, fear, exhaustion and a heavy load (variant encumbrance) give disadvantage too. Returns {"total", "adv", "note"}.
func stealth_roll(c: Dictionary) -> Dictionary:
	var r := ability_check(c, {"skill": "stealth", "label": "Stealth", "log": false})
	var why: Array = r.why
	return {"total": int(r.total), "adv": int(r.adv), "note": (" (%s)" % ", ".join(why)) if not why.is_empty() else ""}

# ---------------------------------------------------------------- ability checks
# Every ability check goes through ability_check: the roll box, a check the DM calls for, contests, grapples,
# escapes and hiding. One place applies what the party brings to a check (PHB p.173-179 and the spells and
# features below), so a buff can't work in one kind of check and be forgotten in another.

## `helper` lends a hand (the Help action, or the DM ticking a helper on a called check): `t` has advantage on
## its next ability check. In a fight it must come before the helper's next turn; outside one it waits.
func give_help(helper: Dictionary, t: Dictionary) -> void:
	remove_effects_where(t, func(e): return e.get("tag", "") == "help_check")
	add_effect(t, {"name": "Helped (next check)", "tag": "help_check", "src": helper.id, "rounds": 1, "tick_cid": helper.id, "tick_on": "start"})
	log_line("%s helps %s: advantage on its next ability check." % [nm(helper), nm(t)])

## The plain ability modifier for a check without a skill or tool, plus Jack of All Trades (half proficiency)
## or Remarkable Athlete (half proficiency rounded up on STR, DEX and CON checks).
func plain_check_bonus(c: Dictionary, ab: String) -> int:
	# A magic item that adds to every ability check (Stone of Good Luck); skills already have it on the sheet.
	var b: int = ability_mod(c, ab) + int(c.get("check_item", 0))
	# Frost Rune (Rune Knight): +2 to Strength and Constitution checks.
	if ab in ["str", "con"] and has_tag(c, "frost_rune"):
		b += 2
	var pb: int = int(c.get("prof", 2))
	var f: Dictionary = c.get("features", {})
	# Otherworldly Glamour (Fey Wanderer 3rd): Charisma checks add the Wisdom modifier (minimum +1).
	if ab == "cha" and f.has("otherworldly_glamour"):
		b += maxi(1, ability_mod(c, "wis"))
	if f.has("remarkable_athlete") and ab in ["str", "dex", "con"]:
		return b + ceili(pb / 2.0)
	if f.has("jack_of_all_trades") or "jack_of_all_trades" in c.get("feats", []):
		return b + int(pb / 2)
	return b

## One ability check by `c`. Options in `o`:
##   ability, skill, tool: what is rolled (a skill or tool picks its own ability unless `ability` is given);
##   dc (0 = none) or vs (the other side's total in a contest, -1 = none);
##   adv (+1 / -1 from the roll box or the DM), mod (a flat bonus or penalty);
##   hidden: the DM rolls in secret, so nothing of the player's is spent or asked (Inspiration, bonus dice);
##   show_dc (default true): false keeps the DC out of the log, the dice tray and any question (a called check);
##   label (dice tray and log), note (added to the log line), against (the creature it is against: Silvery Barbs
##   gives that creature its advantage), log / dice (default true): write the log line / the dice-tray event.
## Advantage: the roll box, Help, Rage (Strength), Peerless Athlete, Living Legend, Blessing of the Trickster and
## elvenkind (Stealth), Silvery Barbs' gift, Inspiration. Disadvantage: the roll box, exhaustion, poisoned,
## frightened, a heavy load on STR / DEX / CON (variant encumbrance), armor that hinders Stealth. Any of each
## cancel out (PHB p.173). After the roll: Reliable Talent, Indomitable Might, Silvery Barbs from an enemy, then
## Bardic Inspiration, Guidance and Emboldening Bond (asked of a player, after seeing the d20, as RAW allows).
## Returns {"total", "roll", "adv", "bonus", "ok", "why", "notes"}: ok is total >= dc (true with no DC).
func ability_check(c: Dictionary, o: Dictionary) -> Dictionary:
	var tool: String = str(o.get("tool", ""))
	var skill: String = "" if tool != "" else str(o.get("skill", ""))
	var ab: String = str(o.get("ability", ""))
	if ab == "":
		ab = str(Crafting.TOOL_ABILITY.get(tool, "dex")) if tool != "" else str(Data.SKILLS.get(skill, "str"))
	var dc: int = int(o.get("dc", 0))
	var vs: int = int(o.get("vs", -1))
	var hidden: bool = bool(o.get("hidden", false))
	# Taking ten times the time (DMG p.237): the d20 counts as a 20, so nothing is rolled or spent on it.
	var t20: bool = bool(o.get("take20", false))
	var show_dc: bool = bool(o.get("show_dc", true))
	var label: String = str(o.get("label", skill.replace("_", " ").capitalize() if skill != "" else ab.to_upper()))
	var against: Dictionary = o.get("against", {})
	# --- the bonus
	var b: int
	var prof := false
	if tool != "" and c.get("kind", "") == "pc":
		b = Crafting.check_bonus(c, tool, ab)
		prof = tool in c.get("tools", []) or tool in c.get("tool_exp", [])
	elif skill != "":
		b = skill_bonus(c, skill)   # Knowledge of the Ages, Emissary of Peace, Pass without Trace
		prof = skill_proficient(c, skill)
		# A skill rolled with another ability (Strength (Intimidation)): swap the ability modifier.
		var home: String = str(Data.SKILLS.get(skill, ab))
		if home != ab:
			b += ability_mod(c, ab) - ability_mod(c, home)
	else:
		b = plain_check_bonus(c, ab)
	b += int(o.get("mod", 0))
	# Dragon Ancestor (Draconic Bloodline 1st): proficiency counts twice on a Charisma check against a dragon.
	if ab == "cha" and c.get("features", {}).has("dragon_ancestor") and str(against.get("type", "")) == "dragon" and prof:
		b += int(c.get("prof", 2))
	# --- advantage and disadvantage
	var has_adv: bool = int(o.get("adv", 0)) > 0
	var has_dis: bool = int(o.get("adv", 0)) < 0
	var why: Array = []
	if ab == "str" and has_tag(c, "rage"):
		has_adv = true
		why.append("rage: adv")
	if WM.candle_adv(self, c):
		has_adv = true
		why.append("Candle of Invocation: adv")
	if skill != "" and skill_adv(c, skill):
		has_adv = true
		why.append("%s: adv" % ("Blessing of the Trickster" if skill == "stealth" and has_tag(c, "trickster_blessing") else "feature"))
	elif skill == "" and tool == "" and check_adv(c, ab):
		has_adv = true
	# Effects on every check of one ability (Adjust Density: Strength).
	for v in mod_list(c, "check_adv"):
		if v is Array and ab in v:
			has_adv = true
			why.append("%s: adv" % ab.to_upper())
	# Aspect of the Beast (Totem Warrior 6th, bear): advantage on Strength checks to push, pull, lift or break things
	# (the game's plain Strength checks, with no skill).
	if ab == "str" and skill == "" and tool == "" and c.get("features", {}).has("aspect_of_the_beast") and c.features.has("totem_spirit_bear"):
		has_adv = true
		why.append("Aspect of the Bear: adv")
	for v in mod_list(c, "check_dis"):
		if v is Array and ab in v:
			has_dis = true
			why.append("%s: dis" % ab.to_upper())
	if skill == "perception" and c.get("tags", {}).has("sight_perception_adv"):
		has_adv = true
		why.append("keen eyes: adv")
	if skill == "investigation" and c.get("tags", {}).has("minute_seeing"):
		has_adv = true
		why.append("Eyes of Minute Seeing: adv")
	if skill == "perception" and c.get("tags", {}).has("alertness"):
		has_adv = true
		why.append("Rod of Alertness: adv")
	if skill == "stealth":
		if c.get("tags", {}).has("stealth_adv"):
			has_adv = true
			why.append("elvenkind: adv")
		if c.get("stealth_dis", false):
			has_dis = true
			why.append("armor: dis")
	# Elegant Maneuver (Swashbuckler 13th): advantage on the next Acrobatics or Athletics check this turn.
	if skill in ["athletics", "acrobatics"] and c.get("turn", {}).get("elegant", false):
		c.turn.erase("elegant")
		has_adv = true
		why.append("Elegant Maneuver: adv")
	if not t20 and c.get("effects", []).any(func(e): return e.get("tag", "") == "help_check"):
		has_adv = true
		why.append("helped: adv")
		var helper: Dictionary = C(str(c.effects.filter(func(e): return e.get("tag", "") == "help_check")[0].get("src", "")))
		remove_effects_where(c, func(e): return e.get("tag", "") == "help_check")
		if not helper.is_empty():
			log_line("  %s has help from %s: advantage." % [nm(c), nm(helper)])
	# Silvery Barbs' gift: advantage on the next attack roll, ability check or saving throw.
	if not t20 and c.get("effects", []).any(func(e): return e.get("one_roll", false)):
		has_adv = true
		remove_effects_where(c, func(e): return e.get("one_roll", false))
	if exhaustion(c) >= 1 or has_cond(c, "poisoned") or has_cond(c, "frightened"):
		has_dis = true
		why.append("dis")
	elif ab in ["str", "dex", "con"] and Inventory.encumbrance_of(s, c).get("dis", false):
		has_dis = true
		why.append("heavy load: dis")
	if not hidden and not t20 and spend_inspiration(c, label.to_lower() + " check"):
		has_adv = true
	var adv: int = 1 if has_adv and not has_dis else (-1 if has_dis and not has_adv else 0)
	# Drunkard's Luck (Drunken Master 11th): 2 ki cancel the disadvantage.
	if t20:
		adv = 0
	if adv < 0 and not hidden and drunkards_luck(c, "%s makes a %s check with disadvantage." % [str(c.get("name", "?")), label], false):
		adv = 0
	# --- the roll
	var r: Dictionary = {"roll": 20, "rolls": [20]} if t20 else Dice.roll_d20(adv, c.get("tags", {}).has("halfling_lucky"))
	if (skill != "" or tool != "") and c.get("features", {}).has("reliable_talent") and int(r.roll) < 10 and (prof if tool != "" else skill_proficient(c, skill)):
		r = {"roll": 10, "rolls": [10]}
	# Silver Tongue (College of Eloquence 3rd): on a Persuasion or Deception check a d20 of 9 or lower counts as a 10.
	# Trance of Order (Clockwork Soul 14th): on every ability check.
	if ((skill in ["persuasion", "deception"] and c.get("features", {}).has("silver_tongue")) or has_tag(c, "trance_of_order")) and int(r.roll) < 10:
		r = {"roll": 10, "rolls": [10]}
	var notes: PackedStringArray = []
	var tot: int = int(r.roll) + b
	# Bolstering Magic (Wild Magic barbarian 6th): + 1d3 to ability checks.
	for dexp in mod_list(c, "check_dice"):
		var cdv: int = Dice.roll(str(dexp)).total
		tot += cdv
		notes.append("+%d (%s)" % [cdv, str(dexp)])
	# Indomitable Might (barbarian 18th): a Strength check totals at least the Strength score.
	if ab == "str" and c.get("features", {}).has("indomitable_might"):
		tot = maxi(tot, int(c.get("scores", {}).get("str", 10)))
	var known: bool = dc > 0 or vs >= 0
	var target: int = dc if dc > 0 else vs + 1
	if not hidden and not t20:
		# Silvery Barbs (an enemy's reaction) on a success it can see: reroll, keep the lower d20.
		# An automatic caster spends it on a contest, or in a fight on a check that only just succeeded.
		if known and tot >= target and _silvery_barbs(c, against, 60, not against.is_empty() or (bool(s.get("in_combat", false)) and tot - target < 5),
				"%s succeeded on a %s check (%d)." % [c.name, label, tot]):
			var r2: int = Dice.d20()
			if r2 < int(r.roll):
				tot += r2 - int(r.roll)
				r = {"roll": r2, "rolls": [r2]}
			notes.append("Silvery Barbs: %d" % tot)
		tot += _check_bonus_dice(c, tot, known, target, label, dc if show_dc else 0, notes)
		# Psi-Bolstered Knack (Soulknife 3rd): a failed check with a proficient skill or tool adds a Psionic Energy die;
		# the die is spent only if that turns it into a success.
		if known and tot < target and c.get("features", {}).has("psionic_power_soulknife") and res_left(c, "psi_dice") > 0 \
				and (prof if tool != "" else (skill != "" and skill_proficient(c, skill))):
			var kn: int = Dice.d(int(c.get("vals", {}).get("psi_die", 6)))
			if tot + kn >= target:
				spend_res(c, "psi_dice")
				tot += kn
				notes.append("Psi-Bolstered Knack +%d" % kn)
	var ok: bool = dc <= 0 or tot >= dc
	var shown_bonus: int = tot - int(r.roll)
	# The last check `c` made, for the Use Guidance action (Guidance added afterwards, by hand). A secret roll
	# isn't the player's to change.
	if not hidden:
		c.last_check = {"label": label, "total": tot, "dc": dc if show_dc else 0, "guided": "Guidance" in ", ".join(notes)}
	if o.get("dice", true):
		dice_event(c.id, label + ((" · DC %d" % dc) if dc > 0 and show_dc else ""), d20_faces(r), shown_bonus, tot,
			("SUCCESS" if ok else "FAIL") if dc > 0 and show_dc else "")
	if o.get("log", true):
		var how: String = " (adv)" if adv > 0 else (" (dis)" if adv < 0 else "")
		log_line("  %s: %d%s %s = [b]%d[/b]%s%s%s" % [nm(c), r.roll, how, Rules.fmt_mod(shown_bonus), tot,
			(" (%s)" % ", ".join(notes)) if not notes.is_empty() else "", str(o.get("note", "")),
			("  [color=%s]%s[/color]" % ["#7fdc7f" if ok else "#ff7f7f", "SUCCESS" if ok else "FAIL"]) if dc > 0 and show_dc else ""])
	return {"total": tot, "roll": int(r.roll), "adv": adv, "bonus": shown_bonus, "ok": ok, "why": why, "notes": notes}

## Bonus dice a creature may add to a check it has just rolled (Bardic Inspiration, Guidance, Emboldening Bond).
## A player is asked after seeing the d20 (RAW: "after rolling the d20 but before the DM says"); an automatic
## user only spends one when it could turn the roll around (`known`: there is a DC or a total to beat), except
## Guidance, which it spends on any check with nothing to compare against (the old behaviour: the cantrip is
## cast for the next check). `shown_dc` is 0 when the DC is hidden from the player. Returns the dice added.
func _check_bonus_dice(c: Dictionary, total: int, known: bool, target: int, label: String, shown_dc: int, notes: PackedStringArray) -> int:
	var added := 0
	var dc_txt: String = (" against DC %d" % shown_dc) if shown_dc > 0 else ""
	for e in c.get("effects", []):
		if e.get("tag", "") != "bardic_inspiration":
			continue
		var need: int = target - total if known else 99
		if need <= 0:
			break
		var manual := fix_manual(c, "bardic_inspiration")
		var bi: int = 0 if manual else bardic_roll(e, "check")
		if fix_use(c, "bardic_inspiration", known and bi >= need,
				"%s's %s check is %d%s. Add your Bardic Inspiration (%s)?" % [c.name, label, total, dc_txt, str(e.die)]):
			if manual:
				bi = bardic_roll(e, "check")
			if known:
				bardic_spent(c, e, "check", bi, bi >= need)
			else:
				remove_effect(c, e.eid)
			notes.append("Bardic Inspiration +%d" % bi)
			log_line("  %s adds Bardic Inspiration: +%d." % [nm(c), bi])
			added += bi
		break
	# Peerless Skill (College of Lore 14th): the bard spends one of its own Bardic Inspiration uses on its check.
	var need_p: int = target - (total + added) if known else 99
	if need_p > 0 and fix_ready(c, "peerless_skill"):
		var pdie: int = int(c.get("vals", {}).get("bardic_die", 6))
		var pman := fix_manual(c, "peerless_skill")
		var pr: int = 0 if pman else Dice.d(pdie)
		if fix_use(c, "peerless_skill", known and pr >= need_p,
				"%s's %s check is %d%s. Spend a Bardic Inspiration die on it (Peerless Skill, d%d)?" % [c.name, label, total + added, dc_txt, pdie]):
			if pman:
				pr = Dice.d(pdie)
			spend_res(c, "bardic_inspiration")
			notes.append("Peerless Skill +%d" % pr)
			log_line("  %s adds Peerless Skill: +%d." % [nm(c), pr])
			added += pr
	var need2: int = target - (total + added) if known else 99
	if has_tag(c, "guidance") and need2 > 0:
		if fix_use(c, "guidance", (not known) or need2 <= 4,
				"%s's %s check is %d%s. Add Guidance (+1d4)? The cantrip ends." % [c.name, label, total + added, dc_txt]):
			var g: int = _spend_guidance(c)
			notes.append("Guidance +%d" % g)
			added += g
	if known and target - (total + added) > 0:
		added += check_helpers(c, total + added, target, label,
			"%s's %s check is %d%s. Add your Emboldening Bond d4?" % [c.name, label, total + added, dc_txt])
	# Pact of the Talisman: the wearer adds a d4 to a failed check (spent when it could turn it around).
	if known and target - (total + added) > 0:
		var td: int = talisman_d4(c, target - (total + added))
		if td > 0:
			notes.append("Talisman +%d" % td)
			added += td
	return added

## The defender's side of a grapple or shove: the better of its Athletics and Acrobatics.
## `vs`: the total the defender must reach to keep the status quo, less one (ties go to the defender).
func _contest_defense(t: Dictionary, vs := -1) -> Dictionary:
	var ab: String = "str" if _escape_bonus(t, "str") >= _escape_bonus(t, "dex") else "dex"
	return skill_check(t, ab, vs)

## Why `c` can't grapple or shove `t` ("" if it can).
func grapple_block_reason(c: Dictionary, t: Dictionary) -> String:
	if t.is_empty() or t.id == c.id:
		return "Pick another creature."
	if size_rank(t) > size_rank(c) + 1:
		return "%s is more than one size larger than %s." % [nm(t), nm(c)]
	return ""

func find_action(c: Dictionary, aid: String) -> Dictionary:
	for a in get_actions(c):
		if a.id == aid:
			return a
	return {}

func _weapon_desc(atk: Dictionary) -> String:
	var dmg: PackedStringArray = []
	for d in atk.get("damage", []):
		dmg.append("%s %s" % [d.dice, d.type])
	var rng = "reach %d ft" % int(atk.get("reach", 5)) if atk.get("melee", true) else "range %d/%d ft" % [int(atk.get("range", 0)), int(atk.get("long_range", 0))]
	var d2 = "%s to hit, %s, %s." % [Rules.fmt_mod(int(atk.get("to_hit", 0))), rng, " + ".join(dmg)]
	if atk.get("desc", "") != "":
		d2 += " " + str(atk.desc)
	return d2

func _monster_action(c: Dictionary, m: Dictionary, cost: String) -> Dictionary:
	var kind: String = m.get("kind", "special")
	var desc: String = m.get("desc", "")
	match kind:
		"multiattack":
			return _act("ma:" + m.id, m.name, "multiattack", cost, "enemy", _reach_of(c), desc if desc != "" else "Attacks: " + ", ".join(m.get("sequence", [])), {"m": m, "cat": "attack"})
		"save":
			var tgt = "enemy"
			var rng = int(m.get("range", 60))
			var area: Dictionary = m.get("area", {})
			if not area.is_empty():
				tgt = "self_area" if area.get("shape", "") in ["cone", "line", "emanation", "cube"] else "point"
				rng = int(m.get("range", area.get("size", 15) if area.get("shape", "") in ["cone", "line"] else 60))
				if area.get("shape", "") == "emanation":
					tgt = "self"
			var d = "DC %d %s save." % [int(m.get("dc", 10)), str(m.get("save", "dex")).to_upper()]
			for p in m.get("damage", []):
				d += " %s %s." % [p.dice, p.type]
			var a = _act("ms:" + m.id, m.name, "msave", cost, tgt, rng, d + " " + desc, {"m": m, "area": area, "cat": "attack"})
			if int(m.get("recharge", 0)) > 0 and not c.recharge.get(m.name, true):
				a.enabled = false
				a.reason = "Recharging"
			return a
		"protector":
			return _act("mp:" + m.id, m.name, "mprotector", cost, "self", 0, "Allies within 10 ft gain %s temporary HP." % m.temp_hp, {"m": m, "cat": "feature"})
		"fiery_teleport":
			return _act("mt:" + m.id, m.name, "mteleport", cost, "point", int(m.get("range", 15)), desc, {"m": m, "cat": "feature"})
	var sp = _act("mx:" + m.id, m.name, "mspecial", cost, "self", 0, desc + " (resolve manually)", {"m": m, "cat": "feature"})
	return sp

func _spell_actions(c: Dictionary) -> Array:
	var out: Array = []
	var seen = {}
	for e in c.casting:
		var ids: Array = e.get("spells", []).duplicate()
		for x in e.get("at_will", []):
			if not x in ids:
				ids.append(x)
		for sid in ids:
			if Data.spell(sid).is_empty():
				continue
			if seen.has(sid):
				# A racial once-a-rest spell the character's class also knows (a tiefling warlock's Hellish Rebuke):
				# the free racial casting is its own action.
				# Likewise a feat's free casting (Fey Touched's Misty Step for a wizard who knows it): "spf:<id>".
				var is_feat: bool = e.has("feat")
				var key: String = ("feat:" if is_feat else "race:") + sid
				if (str(e.get("class", "")) == "race" or is_feat) and c.resources.has("innate_" + sid) and not seen.has(key):
					seen[key] = true
					var ra: Dictionary = _spell_action(c, e, sid)
					ra.id = ("spf:" if is_feat else "spr:") + sid
					ra.name = str(ra.name) + (" (%s)" % str(e.name) if is_feat else " (racial)")
					out.append(ra)
				# A spell a monk pays for in ki that another class of theirs also knows: its own action.
				if int(e.get("ki", 0)) > 0 and int(Data.spell(sid).get("level", 0)) > 0 and not seen.has("ki:" + sid):
					seen["ki:" + sid] = true
					var ka: Dictionary = _spell_action(c, e, sid)
					ka.id = "ki:" + sid
					out.append(ka)
				continue
			seen[sid] = true
			out.append(_spell_action(c, e, sid))
	# Rituals (PHB p.201-202): no slot, 10 minutes longer, so only outside a fight. The quick ritual of the
	# Awakened Spellbook (Order of Scribes) keeps the normal casting time, once per long rest.
	var quick: bool = c.features.has("awakened_spellbook") and c.resources.has("awakened_ritual")
	for e in c.casting:
		for sid in ritual_spells(e):
			if not s.in_combat and not seen.has("rit:" + sid):
				seen["rit:" + sid] = true
				out.append(_spell_action(c, e, sid, 1))
			if quick and str(e["class"]) == "wizard" and not seen.has("ritq:" + sid):
				seen["ritq:" + sid] = true
				out.append(_spell_action(c, e, sid, 2))
	# Psionic Sorcery (Aberrant Mind 6th): a Psionic Spell (the subclass's spells) cast with sorcery points equal to
	# its level instead of a slot, and with no verbal, somatic or (cheap) material component: Silence doesn't stop
	# it and nobody can see it cast to Counterspell it.
	if c.features.has("psionic_sorcery"):
		for e in c.casting:
			if str(e.get("class", "")) != "sorcerer":
				continue
			for sid in e.get("bonus_spells", []):
				var psp: Dictionary = Data.spell(str(sid))
				var plv: int = int(psp.get("level", 0))
				if plv <= 0 or seen.has("psi:" + str(sid)):
					continue
				seen["psi:" + str(sid)] = true
				var pa: Dictionary = _spell_action(c, e, str(sid))
				pa.id = "psi:" + str(sid)
				pa.name = "%s (psionic, %d SP)" % [str(psp.name), plv]
				pa.psi = true
				pa.slots = [plv]
				pa.free_at = 0
				pa.innate = false
				pa.desc = "Psionic Sorcery: %d sorcery point%s instead of a slot, and no components (Silence doesn't stop it; it can't be Counterspelled). %s" % [plv, "" if plv == 1 else "s", str(psp.get("summary", ""))]
				if str(pa.reason) in ["No spell slots", "Silenced"]:
					pa.enabled = true
					pa.reason = ""
				if res_left(c, "sorcery_points") < plv and pa.enabled:
					pa.enabled = false
					pa.reason = "Needs %d sorcery points" % plv
				out.append(pa)
	# Limited Wish (Genie 14th): the spell the warlock wished for, once, with no slot or components ("lw:<id>").
	var lw: String = str(c.get("wish_spell", ""))
	var item_wish: bool = str(c.get("wish_src", "")) != ""
	if lw != "" and (c.features.has("limited_wish") or item_wish) and not Data.spell(lw).is_empty():
		var we: Dictionary = caster_entry(c, "warlock").duplicate() if c.features.has("limited_wish") and not item_wish else {}
		if we.is_empty():
			# A Luck Blade's Wish: the best mental ability sets the numbers.
			var wm: int = maxi(int(c.mods.get("int", 0)), maxi(int(c.mods.get("wis", 0)), int(c.mods.get("cha", 0))))
			we = {"ability": "cha", "mod": wm, "dc": 8 + int(c.prof) + wm, "attack": int(c.prof) + wm, "spells": [], "bonus_spells": [], "pact": false, "max_level": 9, "counts": {}}
		we["class"] = "limited_wish"
		we.name = "Wish" if item_wish else "Limited Wish"
		we.spells = [lw]
		var wa: Dictionary = _spell_action(c, we, lw)
		wa.id = "lw:" + lw
		wa.name = "%s (%s)" % [str(Data.spell(lw).name), "Wish" if item_wish else "Limited Wish"]
		out.append(wa)
	return out

## Classes whose Spellcasting lets them cast rituals (2014 PHB / TCoE): a wizard any ritual in the spellbook
## (prepared or not), a cleric, druid or artificer a prepared one, a bard a known one.
const RITUAL_CLASSES := ["wizard", "cleric", "druid", "bard", "artificer"]

## The ritual spells casting entry `e` can cast as rituals.
## An entry's own "rituals" list counts too: a Pact of the Chain warlock's Find Familiar, the rituals in a Pact of
## the Tome warlock's Book of Shadows (Book of Ancient Secrets).
func ritual_spells(e: Dictionary) -> Array:
	var out: Array = []
	var src: Array = e.get("rituals", []).duplicate()
	if str(e.get("class", "")) in RITUAL_CLASSES:
		src.append_array(e.get("spellbook", []) + e.get("spells", []))
	for sid in src:
		var sp: Dictionary = Data.spell(str(sid))
		if sp.is_empty() or not bool(sp.get("ritual", false)) or sid in out:
			continue
		if int(sp.get("level", 0)) < 1 or int(sp.get("level", 0)) > int(e.get("max_level", 9)):
			continue
		out.append(sid)
	return out

## Whether action `a` can only target a creature its user can see. Most targeted spells say "a creature you
## can see" (Hold Person, Healing Word, Magic Missile, Sacred Flame...); spells with an attack roll can be
## aimed at an unseen creature at disadvantage instead, and touch spells (Cure Wounds) need no sight.
func sight_needed(a: Dictionary) -> bool:
	if not a.has("spell") or a.get("repeat", false) or not a.get("target", "") in ["enemy", "creature", "ally", "ally_other"]:
		return false
	var sp: Dictionary = Data.spell(str(a.spell))
	var cb = sp.get("combat", null)
	if not cb is Dictionary or cb.get("attack", null) != null or cb.get("weapon_attack", false):
		return false
	return int(sp.get("range", 0)) > 5

## Why `o` can't see `t`, as " (in darkness)" etc. for messages ("" for no particular reason).
func sight_reason(o: Dictionary, t: Dictionary) -> String:
	var why: String = Lighting.dark_reason(self, o, t)
	if why != "":
		return " (%s)" % why
	if has_cond(o, "blinded"):
		return " (blinded)"
	if has_cond(t, "invisible"):
		return " (invisible)"
	if obscured_between(o, t):
		return " (heavily obscured)"
	if t.get("hidden", false):
		return " (hidden)"
	return ""

## The hotbar action for casting spell `sid` from casting entry `e` (a class, a race, or an item: see Inventory).
## `ritual`: 1 = cast as a ritual (no slot, 10 minutes longer), 2 = the Awakened Spellbook's quick ritual.
func _spell_action(c: Dictionary, e: Dictionary, sid: String, ritual := 0) -> Dictionary:
	var sp = Data.spell(sid)
	var lv = int(sp.get("level", 0))
	var ct: String = sp.get("casting_time", "action")
	var cb = sp.get("combat", null)
	var cbd: Dictionary = cb if cb is Dictionary else {}
	var tgt: String = cbd.get("target", "self")
	if cbd.get("special", "") in ["spiritual_weapon"]:
		tgt = "enemy"
	if cbd.get("special", "") in ["misty_step", "thunder_step", "dimension_door"]:
		tgt = "point"
	if cbd.get("special", "") == "revivify":
		tgt = "ally_dead"
	var rng = int(sp.get("range", 0))
	if rng < 0 or rng > 5000:
		rng = 5000
	# "Self"-range spells that still pick a creature or point (a range of 0 would mean
	# unlimited reach): conjured blades reach 5 ft, auras 30 ft, weapon riders
	# (Ensnaring Strike, Lightning Arrow, Hail of Thorns) the caster's weapon range.
	if rng == 0 and tgt in ["enemy", "creature", "ally", "point"]:
		if cbd.get("attack", null) == "melee":
			rng = 5
		elif tgt == "ally":
			rng = 30
		else:
			rng = _weapon_range(c)
	if c.get("feats", []).has("spell_sniper") and cbd.get("attack", null) != null:
		rng *= 2
	if sid == "eldritch_blast" and "eldritch_spear" in c.get("invocations", []):
		rng = 300
	var slots: Array = []
	var innate = false
	if ritual > 0:
		slots = [lv]   # a ritual is cast at the spell's own level, without a slot
	elif lv == 0 or sid in e.get("at_will", []):
		slots = [0]
	elif c.resources.has("innate_" + sid) and (str(e.get("class", "")) in ["race", "monster"] or e.has("feat")):
		# Innate magic (a monster's 1/day spells, a tiefling's Hellish Rebuke, a feat's free casting): no slot, at the
		# level it names. Feats that allow it (Fey Touched...) also cast with slots: higher levels, or once it is used.
		if res_left(c, "innate_" + sid) > 0:
			slots = [int(e.get("innate_slot", {}).get(sid, lv))]
			innate = true
		if e.get("slot_cast", false):
			for L in range(lv, 10):
				if slots_free(c, L) > 0 and not (innate and L <= int(slots[0])):
					slots.append(L)
	else:
		for L in range(lv, 10):
			if slots_free(c, L) > 0:
				slots.append(L)
	# Spell Mastery (wizard 18th): the chosen 1st- and 2nd-level spells cost no slot at their lowest level.
	# Signature Spells (20th): each is free at 3rd level once per short rest.
	var free_at := 0
	var free_res := ""
	# Consult the Spirits (Ancestral Guardian 10th): Augury or Clairvoyance without a slot, once per short rest.
	if ritual == 0 and lv > 0 and str(e.get("class", "")) == "consult" and res_left(c, "consult_the_spirits") > 0:
		free_at = lv
		free_res = "consult_the_spirits"
		if not free_at in slots:
			slots.push_front(free_at)
	# Limited Wish (Genie 14th): the wished-for spell, cast once at its own level with no slot (see _spell_actions).
	if ritual == 0 and str(e.get("class", "")) == "limited_wish":
		var item_wish2: bool = str(c.get("wish_src", "")) != ""
		var wish_ok: bool = item_wish2 or res_left(c, "limited_wish") > 0
		slots = [lv] if wish_ok else []
		free_at = lv if wish_ok else 0
		free_res = "item_wish" if item_wish2 else "limited_wish"
	# Restorative Reagents (Alchemist 9th): Lesser Restoration without a slot, INT modifier times per long rest.
	if ritual == 0 and sid == "lesser_restoration" and str(e.get("class", "")) == "artificer" and c.features.has("restorative_reagents") and res_left(c, "restorative_reagents") > 0:
		free_at = lv
		free_res = "restorative_reagents"
		if not free_at in slots:
			slots.push_front(free_at)
	# Candle of Invocation (armory chat 13): a cleric or druid of the candle's alignment casts 1st-level spells with no slot.
	if ritual == 0 and lv == 1 and free_at == 0 and WM.candle_free(self, c, str(e.get("class", ""))):
		free_at = 1
		free_res = "candle"
		if not 1 in slots:
			slots.push_front(1)
	if ritual == 0 and lv > 0 and str(e.get("class", "")) == "wizard":
		if sid in e.get("mastery", []):
			free_at = lv
		var sg: int = (e.get("signature", []) as Array).find(sid)
		if sg >= 0 and res_left(c, "signature_%d" % (sg + 1)) > 0:
			free_at = lv
			free_res = "signature_%d" % (sg + 1)
		if free_at > 0 and not free_at in slots:
			slots.push_front(free_at)
	# Shadow Arts, Searing Arc Strike: a monk's spells cost ki instead of a slot (entry "ki", plus 1 per level above
	# the spell's own up to "ki_max_level").
	var ki_cost: int = int(e.get("ki", 0)) if lv > 0 and ritual == 0 else 0
	if ki_cost > 0:
		slots = []
		for L in range(lv, maxi(lv, int(e.get("ki_max_level", lv))) + 1):
			if res_left(c, "ki") >= ki_cost + L - lv:
				slots.append(L)
	var cost = "action" if ct == "action" else ("bonus" if ct == "bonus" else ("reaction" if ct == "reaction" else "long"))
	if ki_cost > 0 and e.get("after_attack", false):
		cost = "bonus"
	if ritual == 1:
		cost = "long"   # 10 minutes longer: never in a fight
	# Wild Magic Surge: for a minute, 1-action spells take a bonus action.
	if cost == "action" and has_tag(c, "surge_quick"):
		cost = "bonus"
	# Circle of Mortality (Grave Domain): Spare the Dying is a bonus action with a 30 ft range.
	if sid == "spare_the_dying" and c.features.has("circle_of_mortality"):
		cost = "bonus"
		rng = 30
	# Embodiment of the Law (Order Domain 6th), when armed: an enchantment spell of 1st level or higher with a
	# casting time of an action is cast as a bonus action.
	var embody: bool = cost == "action" and lv >= 1 and str(sp.get("school", "")) == "enchantment" and c.features.has("embodiment_of_the_law") \
		and res_left(c, "embodiment_of_the_law") > 0 and bool(c.get("toggles", {}).get("embodiment", false))
	if embody:
		cost = "bonus"
	# Elder Champion (Oath of the Ancients 20th): paladin spells with a casting time of an action take a bonus action.
	var elder: bool = cost == "action" and str(e.get("class", "")) == "paladin" and has_tag(c, "elder_champion")
	if elder:
		cost = "bonus"
	var desc: String = sp.get("summary", "")
	if not cb is Dictionary:
		desc += " [Not automated in combat]"
	if free_at > 0 and free_res == "restorative_reagents":
		desc = "Restorative Reagents: no slot (%d left today). " % res_left(c, free_res) + desc
	elif free_at > 0 and free_res == "candle":
		desc = "Candle of Invocation: no slot at 1st level while you stand in its light. " + desc
	elif free_at > 0 and free_res == "item_wish":
		desc = "Wish (Luck Blade): once, no slot and no components; it spends one of the blade's wishes. " + desc
	elif free_at > 0 and free_res == "limited_wish":
		desc = "Limited Wish: once, no slot and no components; afterwards Limited Wish needs 1d4 long rests. " + desc
	elif free_at > 0:
		desc = ("Consult the Spirits: no slot or components, once per short rest. " if free_res == "consult_the_spirits" else ("Signature Spell: no slot at level %d, once per short rest. " % free_at if free_res != "" else "Spell Mastery: no slot at level %d. " % free_at)) + desc
	# Split Enchantment (Enchantment 10th): an enchantment spell of 1st level or higher that targets one creature
	# can target a second one.
	var split: bool = c.features.has("split_enchantment") and lv >= 1 and str(sp.get("school", "")) == "enchantment" and int(cbd.get("max_targets", 1)) == 1 \
		and tgt in ["enemy", "creature", "ally", "ally_other"] and cbd.get("area", {}).is_empty()
	if split:
		desc = "Split Enchantment: you may pick a second creature. " + desc
	# Quickened Spell turns a 1-action casting time into a bonus action.
	var quick: bool = cost == "action" and str(c.get("toggles", {}).get("metamagic", "")) == "quickened" and res_left(c, "sorcery_points") >= 2
	if quick:
		cost = "bonus"
	var aid: String = ["sp:", "rit:", "ritq:"][ritual] + sid
	var aname: String = sp.name + ["", " (ritual)", " (quick ritual)"][ritual]
	if ritual == 1:
		desc = "Ritual: no spell slot, but it takes 10 minutes longer. " + desc
	elif ritual == 2:
		desc = "Awakened Spellbook: cast as a ritual (no slot) in its normal casting time, once per long rest. " + desc
	var a = _act(aid, aname, "spell", cost if cost != "long" else "action", tgt, rng, desc,
		{"spell": sid, "level": lv, "slots": slots, "class": e["class"], "area": cbd.get("area", {}), "innate": innate,
		 "concentration": sp.get("concentration", false), "max_targets": int(cbd.get("max_targets", 1)), "targets_per_slot": int(cbd.get("targets_per_slot", 0)),
		 "dc": int(e.dc), "spell_attack": int(e.attack), "cat": "spell", "school": sp.get("school", ""),
		 "quickened": quick, "base_cost": "action" if quick or embody or elder else (cost if cost != "long" else "action"), "embodiment": embody,
		 "ritual": ritual, "free_at": free_at, "free_res": free_res, "split": split})
	if ritual == 2:
		a.res = "awakened_ritual"
	if ki_cost > 0:
		a.ki_cost = ki_cost
		a.name = "%s (%d ki%s)" % [sp.name, ki_cost, "+" if slots.size() > 1 else ""]
		a.desc = ("Searing Arc Strike: right after the Attack action, as a bonus action, for 2 ki (+1 ki per level above 1st; at most %d ki). " % (ki_cost + int(e.get("ki_max_level", lv)) - lv) if e.get("after_attack", false) \
			else "Shadow Arts: %d ki instead of a slot, no material components. " % ki_cost) + desc
	# Conjure spells: the caster picks the creature; its challenge rating and the slot set how many come.
	if str(cbd.get("special", "")) == "conjure":
		var cj: Array = conjure_options(sp, cbd.get("conjure", {}), c)
		if not cj.is_empty():
			a.choices = cj
			a.choice_key = "form"
			a.choice_title = "%s: which creatures?" % sp.name
	# Animate Dead, Create Undead: the caster picks what rises; needs bodies nearby (or undead to keep control of).
	if str(cbd.get("special", "")) == "raise_undead":
		var top_slot: int = lv
		for L in slots:
			top_slot = maxi(top_slot, int(L))
		var rt: Dictionary = raise_undead_table(cbd.get("raise", {}), top_slot, lv)
		a.choices = rt.keys().map(func(mid): return [mid, "%s (up to %d at the highest slot you have)" % [str(Data.monster(str(mid)).get("name", mid)), int(rt[mid]) + (1 if c.features.has("undead_thralls") and sid == "animate_dead" else 0)]])
		a.choice_key = "form"
		a.choice_title = "%s: raise what?" % sp.name
	# Shaping spells (armory chat 26, Digging): what the spell does to the ground.
	if str(cbd.get("special", "")) == "earthwork" and MapObjects.DIG.SPELL_CHOICES.has(sid):
		a.choices = MapObjects.DIG.SPELL_CHOICES[sid].duplicate(true)
		a.choice_key = "mode"
		a.choice_title = "%s: what does it do?" % sp.name
	# Armory chat 27 (Building): Wall of Stone's row runs across or away.
	if str(cbd.get("special", "")) == "stone_wall" and MapObjects.BLD.SPELL_CHOICES.has(sid):
		a.choices = MapObjects.BLD.SPELL_CHOICES[sid].duplicate(true)
		a.choice_key = "mode"
		a.choice_title = "%s: which way does it run?" % sp.name
	# Glyph of Warding and Symbol (armory chat 3): what it does, then who sets it off.
	if str(cbd.get("special", "")) in ["glyph", "symbol"]:
		if str(cbd.special) == "glyph":
			a.choices = GLYPH_TYPES.map(func(t): return [t, "Explosive runes: %s damage" % t])
			a.choice_key = "dtype"
			a.choice_title = "Glyph of Warding: what damage?"
		else:
			a.choices = SYMBOLS.keys().map(func(k): return [k, "%s (%s save): %s" % [str(SYMBOLS[k].name), str(SYMBOLS[k].save).to_upper(), str(SYMBOLS[k].text)]])
			a.choice_key = "symbol"
			a.choice_title = "Symbol: which glyph?"
		a.choices2 = Rules.WARDS.duplicate(true)
		a.choice_key2 = "ward"
		a.choice_title2 = "%s: who sets it off? (your party never does)" % sp.name
	# Identify (armory chat 8): which magic item to learn, the caster's or an ally's within reach. Unknown ones are
	# listed first; any other magic item can be checked too (a "potion of healing" may be something else).
	if str(cbd.get("special", "")) == "identify":
		a.choices = identify_choices(c)
		a.choice_key = "item"
		a.choice_title = "Identify: which item?"
		if a.choices.is_empty() and a.enabled:
			a.enabled = false
			a.reason = "No magic item within reach to identify"
	# Summoning spirits: the caster picks the kind (Summon Beast: air, land or water; Tasha's spirits: their kinds).
	if str(cbd.get("special", "")) == "summon_beast":
		a.choices = [["land", "Land (climbs, Pack Tactics)"], ["air", "Air (flies 60 ft, Flyby)"], ["water", "Water (swims, Pack Tactics)"]]
		a.choice_key = "beast"
		a.choice_title = "Summon Beast: which spirit?"
	elif str(cbd.get("special", "")) == "tasha_spirit" and CombatantFactory.SPIRITS.has(sid):
		a.choices = CombatantFactory.SPIRITS[sid].kinds.keys().map(func(k): return [k, str(k).replace("_", " ").capitalize()])
		a.choice_key = "kind"
		a.choice_title = "%s: which kind of spirit?" % sp.name
	# Spells that bring a creature in (combat.summon): the caster picks its form, and what kind of spirit it is.
	if cbd.get("summon", null) is Dictionary:
		var forms: Array = summon_forms(sp, c)
		if forms.size() > 1:
			a.choices = forms.map(func(mid): return [mid, summon_form_label(str(mid), cbd.summon)])
			a.choice_key = "form"
			a.choice_title = "%s: which form?" % sp.name
		var kinds: Array = cbd.summon.get("spirit", [])
		if kinds.size() > 1:
			a.choices2 = kinds.map(func(k): return [k, str(k).capitalize()])
			a.choice_key2 = "spirit"
			a.choice_title2 = "What kind of spirit is it?"
	var secs: int = action_cast_seconds(a, sp)
	if ritual == 2 and res_left(c, "awakened_ritual") <= 0:
		a.enabled = false
		a.reason = "Quick ritual already used (comes back after a long rest)"
	elif sid in e.get("thief", []) and res_left(c, "thief_of_five_fates") <= 0:
		a.enabled = false
		a.reason = "Thief of Five Fates already used (comes back after a long rest)"
	elif slots.is_empty() and ki_cost > 0:
		a.enabled = false
		a.reason = "Needs %d ki" % ki_cost
	elif ki_cost > 0 and e.get("after_attack", false) and s.in_combat and not c.get("turn", {}).get("attacked", false):
		a.enabled = false
		a.reason = "Take the Attack action first"
	elif slots.is_empty():
		a.enabled = false
		a.reason = "Already used (comes back after a %s rest)" % str(c.resources.get("innate_" + sid, {}).get("reset", "long")) if c.resources.has("innate_" + sid) and (str(e.get("class", "")) in ["race", "monster"] or e.has("feat")) else "No spell slots"
	elif cost == "reaction":
		a.enabled = false
		a.reason = "Reaction (cast automatically)"
	elif cost == "long":
		a.enabled = not s.in_combat
		a.reason = "A ritual takes 10 minutes longer: not in a fight" if ritual == 1 else "Casting time too long for combat"
	elif spell_block_reason(c, cost, lv) != "":
		a.enabled = false
		a.reason = spell_block_reason(c, cost, lv)
	elif restcast_block(c, sp, secs) != "":
		a.enabled = false
		a.reason = restcast_block(c, sp, secs)
	# Restcasting: a "long" (ritual / minute+) cast can still be over the time left in the rest.
	if a.enabled and cost == "long" and restcast_block(c, sp, secs) != "":
		a.enabled = false
		a.reason = restcast_block(c, sp, secs)
	# Animate Dead, Create Undead: needs a body in reach, or undead raised before to keep control of.
	if a.enabled and str(cbd.get("special", "")) == "raise_undead" and raisable_bodies(c, maxi(10, rng)).is_empty() and thralls_of(c, sid).is_empty():
		a.enabled = false
		a.reason = "No body of a Small or Medium humanoid within %d ft, and no undead of yours to keep control of" % maxi(10, rng)
	var gp: int = spell_gold_cost(c, a, sp)
	# Warrior of the Gods: bringing a zealot back costs nothing, so the spell stays open while one is on this side.
	if gp > 0 and sid in REVIVE_SPELLS and all_combatants().any(func(o): return o.get("features", {}).has("warrior_of_the_gods") and o.team == c.team):
		gp = 0
	if a.enabled and gp > 0 and Inventory.wealth_cp(Inventory.coins(c)) < gp * 100:
		a.enabled = false
		a.reason = "Needs %d gp of materials, used up by the spell" % gp
	var focus: String = spell_focus_missing(c, a, sp)
	if a.enabled and focus != "":
		a.enabled = false
		a.reason = "Needs a %s (not used up: carry one; shops sell it)" % str(Data.item(focus).get("name", focus))
	# One with the Word (Order of Scribes 14th): spells burned out of the spellbook can't be cast until they return.
	if c.get("word_lost", null) is Dictionary and c.word_lost.has(sid) and str(e.get("class", "")) == "wizard":
		a.enabled = false
		a.reason = "Burned out of the spellbook (back after %d long rest%s)" % [int(c.word_lost[sid]), "" if int(c.word_lost[sid]) == 1 else "s"]
	# Feeblemind: no spells at all. Silence: no spells with a verbal component.
	if mod_any(c, "no_spells"):
		a.enabled = false
		a.reason = "Can't cast spells"
	elif has_tag(c, "rage"):
		a.enabled = false
		a.reason = "Can't cast spells while raging"
	elif mod_any(c, "hopeless") and (cbd.get("save", null) != null or cbd.has("damage") or cbd.get("attack", null) != null) and str(cbd.get("target", "")) in ["enemy", "creature", "point"]:
		a.enabled = false
		a.reason = "Hopeless (Symbol): can't target anyone with harmful magic"
	elif c.get("armor_unproficient", false) and e["class"] != "race":
		a.enabled = false
		a.reason = "Wearing armor you aren't proficient with"
	elif "V" in str(sp.get("components", "")) and (in_zone_flag(c, "silence") or has_tag(c, "surge_mute")) and str(e.get("class", "")) != "limited_wish":
		a.enabled = false
		a.reason = "Silenced"
	return a

## Longest normal range among the creature's weapon attacks (melee reach counts), at least 5 ft.
func _weapon_range(c: Dictionary) -> int:
	var r = 5
	for a in attacks_of(c):
		r = maxi(r, int(a.get("reach", 5)) if a.get("melee", true) else int(a.get("range", 0)))
	return r

func _feature_actions(c: Dictionary) -> Array:
	var out: Array = []
	var f: Dictionary = c.features
	var t: Dictionary = c.get("turn", {})
	var add = func(id: String, name: String, cost: String, target: String, rng: int, desc: String, res: String = "", res_n: int = 1, extra := {}) -> void:
		var a = _act(id, name, "feature", cost, target, rng, desc, extra)
		a.cat = "feature"
		if res != "":
			a.res = res
			if res_left(c, res) < res_n:
				a.enabled = false
				a.reason = "No uses left"
		out.append(a)
	if f.has("rage"):
		if has_tag(c, "rage"):
			add.call("end_rage", "End Rage", "bonus", "self", 0, "Stop raging.")
		else:
			var rage_extra := {}
			if f.has("form_of_the_beast"):
				rage_extra = {"choices": [["bite", "Bite (1d8; heal PB once a turn below half HP)"], ["claws", "Claws (1d6; one extra claw attack a turn)"], ["tail", "Tail (1d8, reach 10 ft)"]],
					"choice_key": "beast", "choice_title": "Form of the Beast: which natural weapon?"}
			add.call("rage", "Rage", "bonus", "self", 0, "Enter a rage: +%d melee damage, resist B/P/S, advantage on STR." % int(c.vals.get("rage_damage", 2)), "rage", 1, rage_extra)
	if f.has("frenzy") and has_tag(c, "rage"):
		var fa = best_melee(c)
		if not fa.is_empty():
			add.call("frenzy", "Frenzied Strike", "bonus", "enemy", int(fa.reach), "Bonus action melee attack while raging.", "", 1, {"atk": fa})
	if f.has("bardic_inspiration"):
		add.call("bardic_inspiration", "Bardic Inspiration", "bonus", "ally_other", 60, "Give an ally a d%d to add to a failed attack or save." % int(c.vals.bardic_die), "bardic_inspiration")
	if f.has("second_wind"):
		add.call("second_wind", "Second Wind", "bonus", "self", 0, "Regain 1d10 + %d HP." % c.class_levels.get("fighter", 1), "second_wind")
	if f.has("action_surge"):
		add.call("action_surge", "Action Surge", "free", "self", 0, "Gain an additional action this turn.", "action_surge")
		if t.get("surged", false):
			out[-1].enabled = false
			out[-1].reason = "Already surged this turn"
	# Arcane Charge (Eldritch Knight 15th): with Action Surge, teleport up to 30 ft.
	if f.has("arcane_charge") and t.get("surged", false) and not t.get("arcane_charged", false):
		add.call("arcane_charge", "Arcane Charge", "free", "point", 30, "With your Action Surge: teleport up to 30 ft to an open space you can see.")
	if f.has("fighting_spirit"):
		add.call("fighting_spirit", "Fighting Spirit", "bonus", "self", 0, "Advantage on weapon attacks this turn and temp HP.", "fighting_spirit")
	if f.has("martial_arts"):
		var ua = _unarmed(c)
		add.call("martial_arts", "Martial Arts Strike", "bonus", "enemy", 5, "Bonus unarmed strike after attacking.", "", 1, {"atk": ua})
		if not t.get("attacked", false) and s.in_combat:
			out[-1].enabled = false
			out[-1].reason = "Take the Attack action first"
	if f.has("ki"):
		add.call("flurry_of_blows", "Flurry of Blows", "bonus", "enemy", 5, "1 ki: two unarmed strikes.", "ki")
		if not t.get("attacked", false) and s.in_combat:
			out[-1].enabled = false
			out[-1].reason = "Take the Attack action first"
		add.call("patient_defense", "Patient Defense", "bonus", "self", 0, "1 ki: Dodge as a bonus action.", "ki")
		add.call("step_of_the_wind", "Step of the Wind", "bonus", "self", 0, "1 ki: Dash and Disengage as a bonus action.", "ki")
	if f.has("hand_of_healing"):
		add.call("hand_of_healing", "Hand of Healing", "action", "ally", 5, "1 ki: heal 1d%d + WIS." % int(c.vals.martial_die), "ki")
	if f.has("lay_on_hands"):
		add.call("lay_on_hands", "Lay on Hands", "action", "ally", 5, "Heal from your pool (%d left)." % res_left(c, "lay_on_hands"), "lay_on_hands")
	if f.has("channel_divinity") or f.has("turn_undead"):
		var cd_desc = "Uses Channel Divinity."
		if f.has("turn_undead"): add.call("turn_undead", "Turn Undead", "action", "self", 30, "Undead within 30 ft: WIS save or turned. " + cd_desc, "channel_divinity")
		if f.has("preserve_life"): add.call("preserve_life", "Preserve Life", "action", "self", 30, "Heal allies within 30 ft (pool %d). " % (5 * c.class_levels.get("cleric", 0)) + cd_desc, "channel_divinity")
		if f.has("radiance_of_the_dawn"): add.call("radiance_of_the_dawn", "Radiance of the Dawn", "action", "self", 30, "Enemies within 30 ft: CON save, 2d10+%d radiant. " % c.class_levels.get("cleric", 0) + cd_desc, "channel_divinity")
		if f.has("twilight_sanctuary"): add.call("twilight_sanctuary", "Twilight Sanctuary", "action", "self", 30, "30 ft aura: allies ending their turn in it gain 1d6+%d temp HP. " % c.class_levels.get("cleric", 0) + cd_desc, "channel_divinity")
		if f.has("balm_of_peace"): add.call("balm_of_peace", "Balm of Peace", "action", "point", maxi(5, int(c.speed)), "Move up to your speed without provoking opportunity attacks; each other creature you pass within 5 ft of regains 2d6+%d HP. Pick where to go (your own space to stay put). " % maxi(1, int(c.mods.wis)) + cd_desc, "channel_divinity")
		if f.has("path_to_the_grave"): add.call("path_to_the_grave", "Path to the Grave", "action", "enemy", 30, "Curse a creature you can see: the next hit on it from you or an ally deals damage it is vulnerable to. " + cd_desc, "channel_divinity")
		if f.has("knowledge_of_the_ages"):
			var sk: Array = []
			for k in Data.SKILLS:
				sk.append([k, Data.pretty(k)])
			add.call("knowledge_of_the_ages", "Knowledge of the Ages", "action", "self", 0, "Proficiency in a skill of your choice for 10 minutes. " + cd_desc, "channel_divinity", 1,
				{"choices": sk, "choice_key": "skill", "choice_title": "Knowledge of the Ages: which skill?"})
		if f.has("read_thoughts"): add.call("read_thoughts", "Read Thoughts", "action", "creature", 60, "WIS save or you read its thoughts for 1 minute and can cast Suggestion on it for free (it fails the save). " + cd_desc, "channel_divinity")
		if f.has("invoke_duplicity"): add.call("invoke_duplicity", "Invoke Duplicity", "action", "point", 30, "Create %s within 30 ft for 1 minute (concentration): advantage on attacks against creatures next to you and it; cast spells from its space. " % ("up to four illusory duplicates" if f.has("improved_duplicity") else "an illusory duplicate") + cd_desc, "channel_divinity")
		if f.has("cloak_of_shadows"): add.call("cloak_of_shadows", "Cloak of Shadows", "action", "self", 0, "Become invisible until the end of your next turn, or until you attack or cast a spell. " + cd_desc, "channel_divinity")
		if f.has("orders_demand"): add.call("orders_demand", "Order's Demand", "action", "self", 30, "Enemies within 30 ft: WIS save or charmed until the end of your next turn (or until they take damage). " + cd_desc, "channel_divinity")
		if f.has("turn_the_unholy"): add.call("turn_the_unholy", "Turn the Unholy", "action", "self", 30, "Fiends and undead within 30 ft: WIS save or turned for 1 minute. " + cd_desc, "channel_divinity")
		if f.has("turn_the_faithless"): add.call("turn_the_faithless", "Turn the Faithless", "action", "self", 30, "Fey and fiends within 30 ft: WIS save or turned for 1 minute. " + cd_desc, "channel_divinity")
		if f.has("abjure_enemy"): add.call("abjure_enemy", "Abjure Enemy", "action", "enemy", 60, "A creature you can see makes a WIS save (fiends and undead at disadvantage) or is frightened with speed 0 for 1 minute; on a success its speed is halved. Either ends if it takes damage; no effect on a creature immune to fear. " + cd_desc, "channel_divinity")
		if f.has("sacred_weapon"): add.call("sacred_weapon", "Sacred Weapon", "action", "self", 0, "1 minute: +CHA to attack rolls with your weapon, which counts as magical and sheds light (bright 20 ft, dim 20 ft more). " + cd_desc, "channel_divinity")
		if f.has("vow_of_enmity"): add.call("vow_of_enmity", "Vow of Enmity", "bonus", "enemy", 10, "Advantage on attacks against the target for 1 minute. " + cd_desc, "channel_divinity")
		if f.has("natures_wrath"): add.call("natures_wrath", "Nature's Wrath", "action", "enemy", 10, "STR or DEX save (its choice) or restrained; it repeats the save at the end of each of its turns. " + cd_desc, "channel_divinity")
		if f.has("conquering_presence"): add.call("conquering_presence", "Conquering Presence", "action", "self", 30, "Enemies within 30 ft: WIS save or frightened of you for 1 minute (repeating the save at the end of each of their turns). " + cd_desc, "channel_divinity")
		if f.has("peerless_athlete") and not has_tag(c, "peerless_athlete"): add.call("peerless_athlete", "Peerless Athlete", "bonus", "self", 0, "10 minutes: advantage on Athletics and Acrobatics, twice the carrying capacity, jumps 10 ft further. " + cd_desc, "channel_divinity")
		if f.has("emissary_of_peace") and not has_tag(c, "emissary_of_peace"): add.call("emissary_of_peace", "Emissary of Peace", "bonus", "self", 0, "+5 to Persuasion checks for 10 minutes. " + cd_desc, "channel_divinity")
	# Paladin features with their own uses.
	if f.has("divine_sense"):
		add.call("divine_sense", "Divine Sense", "action", "self", 60, "Until the end of your next turn, know where every celestial, fiend and undead within 60 ft is (not behind total cover).", "divine_sense")
	if f.has("cleansing_touch"):
		add.call("cleansing_touch", "Cleansing Touch", "action", "ally", 5, "End one spell on yourself or a willing creature you touch (one an enemy cast, if there is one).", "cleansing_touch")
	for capstone in [["holy_nimbus", "Holy Nimbus", "1 minute: bright light 30 ft; enemies starting their turn in it take 10 radiant; advantage on saves against spells of fiends and undead."],
			["elder_champion", "Elder Champion", "1 minute: regain 10 HP at the start of each turn, paladin spells take a bonus action, nearby enemies save at disadvantage against your spells and Channel Divinity."],
			["avenging_angel", "Avenging Angel", "1 hour: fly 60 ft and an aura of menace (30 ft) that frightens enemies who fail a WIS save; attacks against them have advantage."],
			["invincible_conqueror", "Invincible Conqueror", "1 minute: resist all damage, one extra attack with the Attack action, melee weapon crits on 19-20."]]:
		if f.has(capstone[0]) and not has_tag(c, capstone[0]):
			add.call(capstone[0], capstone[1], "action", "self", 0, capstone[2], capstone[0])
	if f.has("living_legend") and not has_tag(c, "living_legend"):
		var ll_free: bool = res_left(c, "living_legend") > 0
		add.call("living_legend", "Living Legend", "bonus", "self", 0, "1 minute: advantage on Charisma checks, once a turn turn a missed weapon attack into a hit, reroll a failed save with your reaction (%s)." % ("once per long rest" if ll_free else "spends a 5th-level slot"))
		if not ll_free and lowest_slot(c, 5) <= 0:
			out[-1].enabled = false
			out[-1].reason = "No uses or 5th-level slots"
	if f.has("emboldening_bond"):
		add.call("emboldening_bond", "Emboldening Bond", "action", "self", 30, "Bond up to %d allies within 30 ft (including you) for 10 minutes." % int(c.prof), "emboldening_bond")
	if f.has("divine_intervention"):
		var cl_lv: int = c.class_levels.get("cleric", 10)
		add.call("divine_intervention", "Divine Intervention", "action", "self", 0, "Call on your deity: it intervenes on a d100 roll of %d or lower%s. The DM decides what it does." % [cl_lv, " (automatic at 20th level)" if cl_lv < 20 else " (always, at 20th level)"], "divine_intervention")
		if int(c.get("di_wait", 0)) > 0:
			out[-1].enabled = false
			out[-1].reason = "Your deity answered recently (%d more long rest%s)" % [int(c.di_wait), "" if int(c.di_wait) == 1 else "s"]
	if f.has("corona_of_light") and not has_tag(c, "corona_of_light"):
		add.call("corona_of_light", "Corona of Light", "action", "self", 60, "1 minute: bright light 60 ft, dim 30 ft more; enemies in the bright light have disadvantage on saves against fire or radiant spells.", "corona_of_light")
	if f.has("eyes_of_night"):
		var eon_free: bool = res_left(c, "eyes_of_night") > 0
		add.call("eyes_of_night", "Share Eyes of Night", "action", "self", 10, "Give up to %d willing creatures within 10 ft darkvision 300 ft for 1 hour (%s)." % [maxi(1, int(c.mods.wis)), "free once per long rest" if eon_free else "spends a spell slot"])
		if not eon_free and lowest_slot(c, 1) <= 0:
			out[-1].enabled = false
			out[-1].reason = "No uses or slots"
	if f.has("vigilant_blessing"):
		add.call("vigilant_blessing", "Vigilant Blessing", "action", "ally", 5, "Touch a creature (you included): advantage on its next initiative roll.")
	if f.has("steps_of_night") and not has_tag(c, "steps_of_night"):
		add.call("steps_of_night", "Steps of Night", "bonus", "self", 0, "In dim light or darkness: fly at your walking speed for 1 minute.", "steps_of_night")
		if out[-1].enabled and Lighting.level_at(self, c.pos) == Lighting.BRIGHT:
			out[-1].enabled = false
			out[-1].reason = "You must be in dim light or darkness"
	if f.has("blessing_of_the_trickster"):
		add.call("blessing_of_the_trickster", "Blessing of the Trickster", "action", "ally_other", 5, "A willing creature has advantage on Stealth checks for 1 hour.")
	if f.has("eyes_of_the_grave"):
		add.call("eyes_of_the_grave", "Eyes of the Grave", "action", "self", 60, "Learn where every undead within 60 ft is until the end of your next turn.", "eyes_of_the_grave")
	for e in c.effects:
		if e.get("tag", "") == "duplicity" and e.get("src", "") == c.id:
			add.call("move_duplicity", "Move Duplicate%s" % ("s" if e.get("dups", []).size() > 1 else ""), "bonus", "point", 150, "Move %s up to 30 ft to the point you pick (within 120 ft of you)." % ("your duplicates" if e.get("dups", []).size() > 1 else "your duplicate"), "", 1, {"eid": e.eid})
	for o in all_combatants():
		for e in o.effects:
			if e.get("tag", "") == "read_thoughts" and str(e.get("src", "")) == c.id and alive(o) and not e.get("suggested", false):
				add.call("read_thoughts_suggestion", "Suggestion on %s (Read Thoughts)" % o.name, "action", "creature", 5000, "Cast Suggestion on %s without a slot; it fails the save automatically." % o.name, "", 1, {"rt_target": o.id})
	if f.has("war_priest"):
		var wa = best_melee(c)
		# A real weapon: a ranged one rather than an unarmed strike.
		if wa.is_empty() or wa.get("unarmed", false):
			var wr = _best_ranged_weapon(c)
			if not wr.is_empty():
				wa = wr
		if not wa.is_empty():
			add.call("war_priest", "War Priest Strike", "bonus", "enemy", int(wa.get("reach", 5)) if wa.get("melee", true) else int(wa.get("long_range", wa.get("range", 80))), "Bonus action weapon attack.", "war_priest", 1, {"atk": wa})
			if not t.get("attacked", false) and s.in_combat:
				out[-1].enabled = false
				out[-1].reason = "Take the Attack action first"
	# War Magic (Eldritch Knight 7th): a bonus weapon attack after casting a cantrip; Improved War Magic (18th): after
	# any spell cast with the action.
	if f.has("war_magic") and (t.get("cantrip", false) or (f.has("improved_war_magic") and t.get("cast_leveled_action", false))):
		var wm = best_melee(c)
		if not wm.is_empty():
			add.call("war_magic", "War Magic Strike", "bonus", "enemy", int(wm.reach), "Bonus weapon attack after %s." % ("casting a spell" if f.has("improved_war_magic") else "a cantrip"), "", 1, {"atk": wm})
	# Battle Magic (College of Valor 14th): one weapon attack as a bonus action after casting a bard spell with the action.
	if f.has("battle_magic") and t.get("bard_action", false):
		var bm: Dictionary = best_melee(c)
		if bm.is_empty():
			for wa in attacks_of(c):
				if is_weapon_attack(wa):
					bm = wa
					break
		if not bm.is_empty():
			add.call("battle_magic", "Battle Magic Strike", "bonus", "enemy", int(bm.reach) if bm.get("melee", true) else int(bm.get("long_range", bm.get("range", 0))), "Bonus weapon attack after casting a bard spell with your action.", "", 1, {"atk": bm})
	if c.get("feats", []).has("polearm_master"):
		for a in attacks_of(c):
			if a.get("weapon", "") in ["glaive", "halberd", "quarterstaff", "spear"]:
				var b: Dictionary = a.duplicate(true)
				b.id = "pam"
				b.damage = [{"dice": "1d4+%d" % int(c.mods[a.ability]), "type": "bludgeoning"}]
				add.call("polearm_master", "Polearm Butt", "bonus", "enemy", int(a.reach), "Bonus 1d4 attack with the haft.", "", 1, {"atk": b})
				if not t.get("attacked", false) and s.in_combat:
					out[-1].enabled = false
					out[-1].reason = "Take the Attack action first"
				break
	if c.get("feats", []).has("great_weapon_master") and t.get("gwm_bonus", false):
		var ga = best_melee(c)
		add.call("gwm_bonus", "Cleave (GWM)", "bonus", "enemy", int(ga.get("reach", 5)), "Bonus attack after a crit or kill.", "", 1, {"atk": ga})
	if f.has("wild_shape"):
		if c.form.is_empty():
			var ws_cost = "bonus" if f.has("combat_wild_shape") else "action"
			add.call("wild_shape", "Wild Shape", ws_cost, "self", 0, "Transform into a beast (max CR %s)." % Data.cr_text(_wild_shape_max_cr(c)), "wild_shape", 1, {"forms": wild_shape_forms(c)})
			if f.has("symbiotic_entity"): add.call("symbiotic_entity", "Symbiotic Entity", "action", "self", 0, "Spend Wild Shape: %d temp HP, stronger spores." % (4 * c.class_levels.get("druid", 2)), "wild_shape")
			if f.has("starry_form"):
				add.call("starry_archer", "Starry Form: Archer", "bonus", "self", 0, "Spend Wild Shape: luminous arrows as a bonus action.", "wild_shape")
				add.call("starry_chalice", "Starry Form: Chalice", "bonus", "self", 0, "Spend Wild Shape: healing spells heal another creature 1d8+WIS.", "wild_shape")
				add.call("starry_dragon", "Starry Form: Dragon", "bonus", "self", 0, "Spend Wild Shape: a roll of 9 or lower counts as 10 on INT and WIS checks and on saves to keep concentration.", "wild_shape")
		else:
			add.call("revert_form", "Revert Form", "bonus", "self", 0, "Return to your normal form.")
			# Combat Wild Shape (Circle of the Moon 2nd): in beast form, a bonus action and a spell slot heal 1d8 per slot level.
			if f.has("combat_wild_shape"):
				var mch: Array = []
				for L in range(1, c.slots_max.size() + 1):
					if slots_free(c, L) > 0:
						mch.append([str(L), "Level %d slot: %dd8 hit points" % [L, L]])
				add.call("moon_heal", "Combat Wild Shape: Heal", "bonus", "self", 0, "Expend a spell slot to regain 1d8 hit points per level of the slot.", "", 1,
					{"choices": mch, "choice_key": "slot_level", "choice_title": "Combat Wild Shape: which slot?"})
				if mch.is_empty():
					out[-1].enabled = false
					out[-1].reason = "No spell slots"
	if has_tag(c, "starry_archer"):
		var e = caster_entry(c, "druid")
		var arrow = {"id": "arrow", "name": "Luminous Arrow", "melee": false, "to_hit": int(e.get("attack", 4)), "damage": [{"dice": "%s+%d" % [_star_die(c), int(c.mods.wis)], "type": "radiant"}], "range": 60, "long_range": 60, "reach": 5, "magic": true, "spell_attack": true}
		add.call("luminous_arrow", "Luminous Arrow", "bonus", "enemy", 60, "Ranged spell attack, 1d8+WIS radiant.", "", 1, {"atk": arrow})
	# Harness Divine Power (TCoE optional): Channel Divinity for an expended slot of up to half the proficiency bonus.
	if f.has("harness_divine_power"):
		var cap: int = ceili(int(c.prof) / 2.0)
		var hch: Array = []
		for L in range(1, mini(cap, c.slots_max.size()) + 1):
			if int(c.slots_used[L - 1]) > 0:
				hch.append([str(L), "Regain a level %d slot" % L])
		add.call("harness_divine_power", "Harness Divine Power", "bonus", "self", 0, "Spend a use of Channel Divinity to regain an expended spell slot of level %d or lower." % cap, "harness_divine_power", 1,
			{"choices": hch, "choice_key": "slot_level", "choice_title": "Harness Divine Power: which slot?"})
		if res_left(c, "channel_divinity") <= 0:
			out[-1].enabled = false
			out[-1].reason = "No Channel Divinity left"
		elif hch.is_empty() and out[-1].enabled:
			out[-1].enabled = false
			out[-1].reason = "No expended slot of level %d or lower" % cap
	# Wild Companion (TCoE optional): a use of Wild Shape casts Find Familiar (a fey) for half the druid level in hours.
	if f.has("wild_companion"):
		var ff := Data.spell("find_familiar")
		var wforms: Array = summon_forms(ff, c).map(func(mid): return [mid, summon_form_label(str(mid), ff.get("combat", {}).get("summon", {}))])
		add.call("wild_companion", "Wild Companion", "action", "point", 10, "Spend a use of Wild Shape: a fey spirit takes an animal form and serves you as a familiar for %d hour%s." % [maxi(1, int(c.class_levels.get("druid", 2)) / 2), "" if int(c.class_levels.get("druid", 2)) / 2 <= 1 else "s"], "wild_shape", 1,
			{"choices": wforms, "choice_key": "form", "choice_title": "Wild Companion: which form?"})
	# Summon Wildfire Spirit (Circle of Wildfire 2nd): a use of Wild Shape calls the spirit to a space within 30 ft.
	if f.has("summon_wildfire_spirit"):
		add.call("summon_wildfire_spirit", "Summon Wildfire Spirit", "action", "point", 30, "Spend a Wild Shape use: a wildfire spirit appears (HP %d); creatures within 10 ft of it make a DEX save (DC %d) or take 2d6 fire. It lasts 1 hour and fights on your side. A new one replaces the old." % [5 + 5 * int(c.class_levels.get("druid", 2)), int(caster_entry(c, "druid").get("dc", 10))], "wild_shape")
	# Natural Recovery (Circle of the Land 2nd), after a short rest: the same, for half the druid level.
	if f.has("natural_recovery") and not s.in_combat and int(c.get("nature_budget", 0)) > 0:
		var nb: int = int(c.nature_budget)
		for L in range(1, mini(6, c.slots_max.size() + 1)):
			if L <= nb and int(c.slots_used[L - 1]) > 0:
				add.call("nature_rec_%d" % L, "Recover Lv%d Slot (Natural Recovery)" % L, "free", "self", 0, "Natural Recovery: regain an expended level %d slot (%d of %d levels left to recover after this short rest)." % [L, nb, ceili(c.class_levels.get("druid", 2) / 2.0)], "", 1, {"slot_level": L})
	# Arcane Recovery, after a short rest: regain expended slots one at a time, up to the level budget.
	if f.has("arcane_recovery") and not s.in_combat and int(c.get("arcane_budget", 0)) > 0:
		var budget: int = int(c.arcane_budget)
		for L in range(1, mini(6, c.slots_max.size() + 1)):
			if L <= budget and int(c.slots_used[L - 1]) > 0:
				add.call("arcane_rec_%d" % L, "Recover Lv%d Slot" % L, "free", "self", 0, "Arcane Recovery: regain an expended level %d slot (%d of %d levels left to recover after this short rest)." % [L, budget, ceili(c.class_levels.get("wizard", 1) / 2.0)], "", 1, {"slot_level": L})
	if f.has("font_of_magic"):
		var costs = {1: 2, 2: 3, 3: 5, 4: 6, 5: 7}
		for L in range(1, 6):
			if L <= int(c.class_levels.get("sorcerer", 0) / 2.0 + 0.5) or L == 1:
				add.call("fom_%d" % L, "Create Lv%d Slot" % L, "bonus", "self", 0, "Spend %d sorcery points for a level %d spell slot." % [costs[L], L], "sorcery_points", costs[L], {"slot_level": L, "sp_cost": costs[L]})
		# ...and the other way: a spell slot becomes sorcery points equal to its level (never above the maximum).
		if c.resources.has("sorcery_points"):
			var spr: Dictionary = c.resources.sorcery_points
			for L in range(1, c.slots_max.size() + 1):
				if slots_free(c, L) > 0:
					add.call("fos_%d" % L, "Lv%d Slot → %d Point%s" % [L, L, "" if L == 1 else "s"], "bonus", "self", 0, "Expend a level %d spell slot to gain %d sorcery point%s (up to your maximum of %d)." % [L, L, "" if L == 1 else "s", int(spr.max)], "", 1, {"slot_level": L})
					if int(spr.cur) >= int(spr.max):
						out[-1].enabled = false
						out[-1].reason = "Sorcery points are full"
	if f.has("hexblades_curse"):
		add.call("hexblades_curse", "Hexblade's Curse", "bonus", "enemy", 30, "Curse a creature: +%d damage, crit on 19-20." % int(c.prof), "hexblades_curse")
	if f.has("healing_light"):
		add.call("healing_light", "Healing Light", "bonus", "ally", 60, "Spend up to %d d6 from your pool to heal." % maxi(1, int(c.mods.cha)), "healing_light")
	if f.has("fey_presence"):
		add.call("fey_presence", "Fey Presence", "action", "self", 10, "Creatures within 10 ft: WIS save or frightened.", "fey_presence")
	if f.has("bladesong") and not has_tag(c, "bladesong"):
		add.call("bladesong", "Bladesong", "bonus", "self", 0, "+%d AC, +10 ft speed, advantage on Acrobatics, +%d on concentration saves for 1 minute. Not in medium or heavy armor, with a shield or a two-handed weapon." % [maxi(1, int(c.mods.int)), maxi(1, int(c.mods.int))], "bladesong")
		var bwhy := bladesong_problem(c)
		if bwhy != "":
			out[-1].enabled = false
			out[-1].reason = bwhy
	# Adjust Density (Graviturgy 2nd, EGtW): halve or double a Large or smaller creature's weight, concentration.
	if f.has("adjust_density"):
		add.call("adjust_density", "Adjust Density", "action", "creature", 30, "Concentration, 1 minute. Halve a Large or smaller creature's weight (+10 ft speed, disadvantage on STR checks and saves) or double it (-10 ft speed, advantage on STR checks and saves).", "", 1,
			{"choices": [["halve", "Halve its weight (lighter, faster)"], ["double", "Double its weight (heavier, slower)"]], "choice_key": "density", "choice_title": "Adjust Density: lighter or heavier?"})
	if f.has("momentary_stasis"):
		add.call("momentary_stasis", "Momentary Stasis", "action", "enemy", 60, "CON save or incapacitated with 0 speed until the end of your next turn.", "momentary_stasis")
	if f.has("eldritch_cannon") and not _has_cannon(c):
		var has_free = res_left(c, "eldritch_cannon") > 0 or lowest_slot(c, 1) > 0
		add.call("eldritch_cannon", "Eldritch Cannon", "action", "self", 5, "Create a cannon (free once per long rest, then costs a spell slot).", "", 1, {"cannons": CANNON_TYPES})
		if not has_free:
			out[-1].enabled = false
			out[-1].reason = "No uses or slots"
	if c.resources.has("defensive_field"):
		add.call("defensive_field", "Defensive Field", "bonus", "self", 0, "Gain %d temp HP." % c.class_levels.get("artificer", 3), "defensive_field")
	if c.tags.has("breath_weapon") and c.has("breath"):
		var br: Dictionary = c.breath
		add.call("breath_weapon", "Breath Weapon", "action", "self_area", int(br.get("size", 15)), "%s %s %s, DC %d %s save." % [c.vals.breath_dice, br.type, br.shape, int(c.vals.breath_dc), str(br.save).to_upper()], "breath_weapon", 1, {"area": {"shape": br.shape, "size": int(br.get("size", 15))}})
	if c.tags.has("healing_hands"):
		add.call("healing_hands", "Healing Hands", "action", "ally", 5, "Heal %d HP." % int(c.level), "healing_hands")
	if c.tags.has("fey_step"):
		add.call("fey_step", "Fey Step", "bonus", "point", 30, "Teleport up to 30 ft.", "fey_step")
	if c.tags.has("hidden_step"):
		add.call("hidden_step", "Hidden Step", "bonus", "self", 0, "Become invisible until your next turn or until you attack.", "hidden_step")
	if has_tag(c, "surge_teleport"):
		add.call("surge_blink", "Surge Blink", "bonus", "point", 20, "Wild Magic Surge: teleport up to 20 ft.")
	if c.tags.has("hungry_jaws") and c.form.is_empty():
		var bite: Dictionary = _unarmed(c).duplicate(true)
		bite.id = "hungry_jaws"
		bite.name = "Hungry Jaws"
		add.call("hungry_jaws", "Hungry Jaws", "bonus", "enemy", 5, "Bonus action bite; on a hit gain %d temporary HP." % maxi(1, int(c.mods.get("con", 0))), "hungry_jaws", 1, {"atk": bite})
	if c.tags.has("shell_defense") and not has_tag(c, "shell_defense"):
		add.call("shell_defense", "Shell Defense", "action", "self", 0, "Withdraw into your shell: +4 AC, advantage on STR and CON saves, disadvantage on DEX saves, prone, speed 0, no reactions. A bonus action brings you out.")
	if c.tags.has("grovel"):
		add.call("grovel", "Grovel, Cower, and Beg", "action", "self", 10, "Until the end of your next turn, allies have advantage on attacks against enemies within 10 ft of you that can see you.", "grovel")
	if c.tags.has("radiant_soul") and c.resources.has("radiant_soul") and not has_tag(c, "radiant_soul"):
		add.call("radiant_soul", "Celestial Revelation", "bonus", "self", 0, "For 1 minute, once per turn add %d radiant damage." % int(c.level), "radiant_soul")
	if f.has("planar_warrior"):
		add.call("planar_warrior", "Planar Warrior", "bonus", "enemy", 30, "Your next hit on the target this turn deals +1d8 force.")
	if not c.conc.is_empty() and c.conc.spell in ["hunters_mark", "hex"]:
		var marked = false
		for o in all_combatants():
			for e in o.effects:
				if e.get("tag", "") in ["hunters_mark", "hex"] and e.get("src", "") == c.id and alive(o) and o.hp > 0:
					marked = true
		if not marked:
			add.call("move_mark", "Move " + Data.spell(c.conc.spell).get("name", "Mark"), "bonus", "enemy", 90, "Shift your mark to a new creature.")
	for e in c.effects:
		match e.get("tag", ""):
			"abeyance_bead":
				# Arcane Abeyance: a spell frozen in a bead. Its holder lets it go with an action, or hands it on.
				var ba: Dictionary = _bead_action(c, e)
				if not ba.is_empty():
					out.append(ba)
					var bhanded: bool = s.in_combat and t.get("interacted", false)
					add.call("bead_give:" + str(e.eid), "Give %s" % str(e.name), "action" if bhanded else "free", "ally_other", 5,
						"Hand the bead to a creature within 5 ft; it can release the spell with its own action%s." % (" (Use an Object: free interaction already used)" if bhanded else " (free object interaction)"), "", 1, {"eid": e.eid})
			"spiritual_weapon":
				var sw = {"id": "sw", "name": "Spiritual Weapon", "melee": true, "to_hit": int(e.attack), "damage": [{"dice": e.dice, "type": "force"}], "reach": 60, "range": 0, "long_range": 0, "magic": true, "spell_attack": true}
				# (Quaal's Feather Token's whip works the same way: armory chat 8.)
				if e.get("whip", false):
					sw.name = "Feather Token Whip"
				add.call("spiritual_weapon_attack", str(sw.name), "bonus", "enemy", 60, "Melee spell attack with your floating weapon." if not e.get("whip", false) else "Crack the floating whip at a creature (+9 to hit, 1d6 + 5 force).", "", 1, {"atk": sw})
			"vampiric_touch":
				var vt = {"id": "vt", "name": "Vampiric Touch", "melee": true, "to_hit": int(e.attack), "damage": [{"dice": e.dice, "type": "necrotic"}], "reach": 5, "range": 0, "long_range": 0, "magic": true, "spell_attack": true, "drain": true}
				add.call("vampiric_touch_attack", "Vampiric Touch", "action", "enemy", 5, "Melee spell attack; heal half the damage.", "", 1, {"atk": vt})
			"magic_stone":
				var ms = {"id": "ms", "name": "Magic Stone", "melee": false, "to_hit": int(e.attack), "damage": [{"dice": e.dice, "type": "bludgeoning"}], "reach": 5, "range": 60, "long_range": 60, "magic": true, "spell_attack": true}
				add.call("magic_stone_throw", "Throw Magic Stone (%d)" % int(e.uses), "action", "enemy", 60, "Ranged spell attack, %s bludgeoning." % e.dice, "", 1, {"atk": ms, "eid": e.eid})
				add.call("magic_stone_drop", "Drop Magic Stone (%d)" % int(e.uses), "free", "point", 5, "Set one stone down in your space or an adjacent one, where another creature can pick it up.", "", 1, {"eid": e.eid})
				# Handing a stone over is an object interaction: free once a turn, then Use an Object.
				# Outside combat it costs nothing, so a caster can arm its servants before a fight.
				var handed: bool = s.in_combat and t.get("interacted", false)
				add.call("magic_stone_give", "Give Magic Stone (%d)" % int(e.uses), "action" if handed else "free", "ally_other", 5,
					"Hand one stone to a creature within 5 ft; it can throw it on its own turn%s." % (" (Use an Object: free interaction already used)" if handed else " (free object interaction)"), "", 1, {"eid": e.eid})
			"dragons_breath":
				var br: Dictionary = e.get("breath", {})
				if not br.is_empty():
					var bsz: int = int(br.get("size", 15))
					add.call("dragons_breath", "Dragon's Breath", "action", "self_area", bsz, "Exhale a %d-ft %s: DC %d %s save, %s %s (half on a success)." % [bsz, br.get("shape", "cone"), int(e.get("dc", 13)), str(br.get("save", "dex")).to_upper(), br.dice, br.get("type", "fire")], "", 1, {"area": {"shape": br.get("shape", "cone"), "size": bsz}, "eid": e.eid})
			"swift_quiver":
				var ra = _best_ranged_weapon(c)
				if not ra.is_empty():
					add.call("swift_quiver", "Swift Quiver", "bonus", "enemy", int(ra.get("range", 80)), "Two ranged weapon attacks as a bonus action.", "", 1, {"atk": ra})
	# Magic stones lying within reach. The first pickup in a turn is the free object interaction;
	# another one takes the Use an Object action.
	var near_stone = false
	for it in ground_items():
		if it.get("kind", "") == "magic_stone" and dist_to_cell(c, it.pos) <= 5:
			near_stone = true
			break
	if near_stone:
		var used: bool = s.in_combat and t.get("interacted", false)
		add.call("magic_stone_pickup", "Pick Up Magic Stone", "action" if used else "free", "point", 5,
			"Pick up a magic stone in your space or an adjacent one%s." % (" (Use an Object: free interaction already used)" if used else " (free object interaction)"))
	# Witch Bolt / Heat Metal: keep hurting the creature the spell is locked on to.
	var su: Dictionary = c.conc.get("sustain", {}) if c.conc is Dictionary else {}
	if not su.is_empty():
		var ssp = Data.spell(su.get("spell", ""))
		var sdata: Dictionary = ssp.get("combat", {}).get("sustain", {}) if ssp.get("combat", null) is Dictionary else {}
		var st = C(su.get("target", ""))
		if not sdata.is_empty() and not st.is_empty() and alive(st):
			var dd: PackedStringArray = []
			for d in sdata.get("damage", []):
				dd.append("%s %s" % [d.dice, d.type])
			add.call("sustain_spell", "%s: %s" % [ssp.name, st.name], str(sdata.get("cost", "action")), "self", int(sdata.get("range", 30)), "Deal %s to %s again." % [" + ".join(dd), st.name])
			if s.in_combat and int(su.get("cast_serial", -1)) == int(c.get("turn", {}).get("serial", -2)):
				out[-1].enabled = false
				out[-1].reason = "Starts on your next turn"
	out.append_array(_subclass_actions(c, add))
	out.append_array(_repeat_actions(c))
	return out

## Subclass actions added in the 2026-11 audit (see _subclass_feature for what they do).
func _subclass_actions(c: Dictionary, _add: Callable) -> Array:
	var out: Array = []
	var f: Dictionary = c.features
	var t: Dictionary = c.get("turn", {})
	var raging: bool = has_tag(c, "rage")
	var gate = func(ok: bool, why: String) -> void:
		if not ok and not out.is_empty():
			out[-1].enabled = false
			out[-1].reason = why
	var mk = func(id: String, name: String, cost: String, target: String, rng: int, desc: String, res: String = "", res_n: int = 1, extra := {}) -> void:
		var a = _act(id, name, "feature", cost, target, rng, desc, extra)
		a.cat = "feature"
		if res != "":
			a.res = res
			a.res_n = res_n
			if res_left(c, res) < res_n:
				a.enabled = false
				a.reason = "No uses left"
		out.append(a)
	# --- Barbarian
	if f.has("intimidating_presence"):
		mk.call("intimidating_presence", "Intimidating Presence", "action", "enemy", 30, "A creature you can see within 30 ft: WIS save (DC %d) or frightened of you until the end of your next turn." % int(c.vals.get("cha_dc", 10)))
	if f.has("zealous_presence"):
		mk.call("zealous_presence", "Zealous Presence", "bonus", "self", 60, "Up to ten allies within 60 ft (you included) have advantage on attack rolls and saves until the start of your next turn.", "zealous_presence")
	if f.has("storm_aura") and raging:
		var env: String = str(c.choices.get("storm_aura", "desert"))
		var sd := {"desert": "Each other creature within 10 ft takes %d fire damage." % int(c.vals.storm_aura), "sea": "One creature within 10 ft: DEX save or %dd6 lightning damage (half on a success)." % int(c.vals.storm_aura_dice), "tundra": "Up to %s creatures within 10 ft gain %d temporary HP." % ["all", int(c.vals.storm_aura)]}
		mk.call("storm_aura", "Storm Aura (%s)" % env.capitalize(), "bonus", "enemy" if env == "sea" else "self", 10, sd.get(env, ""))
	for e in c.effects:
		if e.get("tag", "") == "wild_surge" and raging:
			match int(e.get("roll", 0)):
				2: mk.call("surge_teleport", "Wild Surge: Teleport", "bonus", "point", 30, "Teleport up to 30 ft to an unoccupied space you can see.")
				3: mk.call("surge_spirit", "Wild Surge: Spirit", "bonus", "enemy", 30, "An intangible spirit bursts next to a creature within 30 ft: it and creatures within 5 ft of it make a DEX save or take 1d6 force damage.")
				8: mk.call("surge_bolt", "Wild Surge: Bolt of Light", "bonus", "enemy", 30, "A creature within 30 ft: CON save or 1d6 radiant damage and blinded until the start of your next turn.")
	# Uses that come back after a rest, or for a spell slot of min_lv or higher (Universal Speech, Performance of
	# Creation, Animating Performance). Paid in _subclass_feature (_pay_res_or_slot).
	var res_or_slot = func(res: String, min_lv: int) -> void:
		var ra: Dictionary = out[-1]
		ra.alt_res = res
		ra.slot_alt = min_lv
		if res_left(c, res) <= 0 and lowest_slot(c, min_lv) <= 0:
			ra.enabled = false
			ra.reason = "No uses left and no spell slot of level %d or higher" % min_lv
		elif res_left(c, res) <= 0:
			ra.desc = "Uses a spell slot of level %d or higher (the free use is spent). " % min_lv + str(ra.desc)
	if f.has("magic_awareness"):
		mk.call("magic_awareness", "Magic Awareness", "action", "self", 60, "Until the end of your next turn you know where every spell or magical effect of 1st level or higher within 60 ft is, and its school: creatures under a spell can't hide from you.", "magic_awareness")
	if f.has("bolstering_magic"):
		mk.call("bolstering_magic", "Bolstering Magic", "action", "ally", 5, "Touch a creature (you too): +1d3 to its attack rolls and ability checks for 10 minutes, or it regains an expended spell slot of a level up to 1d3 (a creature can only have a slot back once per long rest).", "bolstering_magic", 1,
			{"choices": [["bolster", "Bolster: +1d3 to attack rolls and ability checks for 10 minutes"], ["slot", "Restore an expended spell slot (level up to 1d3)"]], "choice_key": "mode", "choice_title": "Bolstering Magic: which benefit?"})
	# --- Bard colleges (2026-12 audit)
	if f.has("unbreakable_majesty") and not has_tag(c, "unbreakable_majesty"):
		mk.call("unbreakable_majesty", "Unbreakable Majesty", "bonus", "self", 0, "1 minute: the first time a creature attacks you on a turn, it makes a CHA save (DC %d) or can't attack you this turn; if it saves, it has disadvantage on saves against your spells until the end of your next turn." % best_spell_dc(c), "unbreakable_majesty")
	if f.has("enthralling_performance"):
		mk.call("enthralling_performance", "Enthralling Performance", "long", "self", 60, "Perform for a minute (not in a fight): up to %d humanoids within 60 ft who watched make a WIS save (DC %d) or are charmed by you for 1 hour, friendly to your side until any of you harms them." % [maxi(1, int(c.mods.cha)), best_spell_dc(c)], "enthralling_performance")
		gate.call(not s.in_combat, "Takes a minute of performing: not in a fight")
	if f.has("words_of_terror"):
		mk.call("words_of_terror", "Words of Terror", "long", "creature", 30, "Speak alone with a humanoid for a minute (not in a fight): WIS save (DC %d) or it is frightened of you for 1 hour. If it succeeds it doesn't know you tried." % best_spell_dc(c), "words_of_terror")
		gate.call(not s.in_combat, "Takes a minute of talking: not in a fight")
	if c.get("shadow", null) is Dictionary and not has_tag(c, "mantle_shadow"):
		mk.call("wear_shadow", "Wear Shadow: %s" % str(c.shadow.get("name", "?")), "action", "self", 0, "Mantle of Whispers: put on %s's shadow for 1 hour, taking its appearance (+5 to Deception checks to pass as it). The shadow is used up." % str(c.shadow.get("name", "?")))
	if f.has("shadow_lore"):
		mk.call("shadow_lore", "Shadow Lore", "action", "creature", 30, "A creature within 30 ft: WIS save (DC %d) or charmed by you for 8 hours, obeying you for fear its secret gets out. It won't harm you or your allies, but won't risk itself fighting for you either." % best_spell_dc(c), "shadow_lore")
	if f.has("universal_speech"):
		mk.call("universal_speech", "Universal Speech", "action", "self", 60, "Up to %d creatures within 60 ft understand you for 1 hour, whatever language you speak. Once per long rest, then for a spell slot." % maxi(1, int(c.mods.cha)))
		res_or_slot.call("universal_speech", 1)
	if f.has("performance_of_creation") and c.get("inventory", null) is Array:
		var crescendo: bool = f.has("creative_crescendo")
		mk.call("performance_of_creation", "Performance of Creation", "action", "self", 0, "Create a nonmagical item%s in your hands; it shimmers faintly, no shop will buy it, and it lasts %d hours. Making another unmakes the last.%s" % [
			"" if crescendo else " worth up to %d gp" % (20 * int(c.class_levels.get("bard", 3))), int(c.prof),
			(" Creative Crescendo: up to %d items at once, any value." % maxi(1, int(c.mods.cha))) if crescendo else ""], "", 1,
			{"choices": creation_items(c, crescendo), "choice_key": "item", "choice_title": "Performance of Creation: create what?"})
		res_or_slot.call("performance_of_creation", 2)
		if int(c.get("crescendo_left", 0)) > 0:
			mk.call("creative_crescendo", "Creative Crescendo: another item (%d left)" % int(c.crescendo_left), "free", "self", 0, "Part of the same performance: create one more item, of any value.", "", 1,
				{"choices": creation_items(c, true), "choice_key": "item", "choice_title": "Creative Crescendo: create what?"})
	if f.has("animating_performance"):
		mk.call("animating_performance", "Animating Performance", "action", "point", 30, "Animate a Large or smaller nonmagical object within 30 ft as a Dancing Item for 1 hour (AC 16, %d HP, fly 30 ft; Force-Empowered Slam: your spell attack, 1d10 + %d force). It acts right after you, as you direct." % [10 + 5 * int(c.class_levels.get("bard", 6)), int(c.prof)])
		res_or_slot.call("animating_performance", 3)
	# --- Monk
	if f.has("stillness_of_mind"):
		mk.call("stillness_of_mind", "Stillness of Mind", "action", "self", 0, "End one effect on yourself that is charming or frightening you.")
		gate.call(has_cond(c, "charmed") or has_cond(c, "frightened"), "You aren't charmed or frightened")
	if f.has("empty_body") and not has_tag(c, "empty_body"):
		mk.call("empty_body", "Empty Body", "action", "self", 0, "4 ki: invisible for 1 minute, and resistance to all damage but force.", "ki", 4)
	if f.has("wholeness_of_body"):
		mk.call("wholeness_of_body", "Wholeness of Body", "action", "self", 0, "Regain %d hit points." % (3 * int(c.class_levels.get("monk", 6))), "wholeness_of_body")
	if f.has("quivering_palm"):
		for o in all_combatants():
			if str(o.get("qp_by", "")) == c.id and alive(o):
				mk.call("quivering_palm_end", "Quivering Palm: %s" % o.name, "action", "self", 5000, "End the vibrations in %s: CON save (DC %d) or drop to 0 HP; on a success, 10d10 necrotic damage." % [o.name, int(c.vals.ki_dc)], "", 1, {"qp_target": o.id})
	if f.has("shadow_step"):
		mk.call("shadow_step", "Shadow Step", "bonus", "point", 60, "From dim light or darkness, teleport up to 60 ft to dim light or darkness; advantage on your next melee attack this turn.")
		gate.call(Lighting.level_at(self, c.pos) != Lighting.BRIGHT, "You must be in dim light or darkness")
	if f.has("arms_of_the_astral_self") and not has_tag(c, "astral_arms"):
		mk.call("astral_arms", "Arms of the Astral Self", "bonus", "self", 10, "1 ki, 10 minutes: unarmed strikes use WIS, reach 10 ft and deal force damage. Creatures within 10 ft: DEX save or 2 martial arts dice of force damage.", "ki", 1)
	if f.has("path_of_the_kensei") and not has_tag(c, "kensei_shot"):
		mk.call("kensei_shot", "Kensei's Shot", "bonus", "self", 0, "This turn, your ranged weapon attacks deal 1d4 extra damage.")
	if f.has("searing_sunburst"):
		mk.call("searing_sunburst", "Searing Sunburst", "action", "point", 150, "A 20-ft-radius burst of light: CON save (DC %d) or 2d6 radiant damage." % int(c.vals.ki_dc), "", 1, {"area": {"shape": "sphere", "size": 20}})
	# --- Rogue
	if f.has("psychic_veil") and not has_cond(c, "invisible"):
		mk.call("psychic_veil", "Psychic Veil", "action", "self", 0, "Become invisible for 1 hour, until you damage a creature or force a save (once per long rest, or spend a Psionic Energy die).")
	# Psychic Teleportation (Soulknife 9th): spend a Psionic Energy die to teleport up to 10 x its roll in feet.
	if f.has("soul_blades"):
		mk.call("psychic_teleport", "Psychic Teleportation", "bonus", "point", 10 * int(c.vals.get("psi_die", 6)), "Spend a Psionic Energy die: teleport to an open space you can see, up to 10 times the roll in feet (d%d). A space beyond the roll wastes the jump." % int(c.vals.get("psi_die", 6)), "psi_dice")
	# Sudden Strike (Scout 17th): after the Attack action, one more attack as a bonus action. It can Sneak Attack a
	# different creature even if Sneak Attack was already used this turn.
	if f.has("sudden_strike"):
		var sw: Dictionary = best_melee(c)
		var swr: Dictionary = _best_ranged_weapon(c)
		if not swr.is_empty() and (sw.is_empty() or sw.get("unarmed", false) or not enemies_of(c).any(func(o): return dist(c, o) <= int(sw.get("reach", 5)))):
			sw = swr
		if not sw.is_empty():
			var sdup: Dictionary = sw.duplicate(true)
			sdup.sudden_strike = true
			var srange: int = int(sdup.get("reach", 5)) if sdup.get("melee", true) else int(sdup.get("long_range", sdup.get("range", 80)))
			mk.call("sudden_strike", "Sudden Strike", "bonus", "enemy", srange, "After the Attack action: one more attack with %s. It can Sneak Attack a creature you haven't Sneak Attacked this turn." % str(sw.get("name", "your weapon")), "", 1, {"atk": sdup})
			gate.call(not s.in_combat or t.get("attacked", false), "Take the Attack action first")
	# Versatile Trickster (Arcane Trickster 13th): the Mage Hand distracts a creature: advantage on attacks against it this turn.
	if f.has("versatile_trickster"):
		mk.call("versatile_trickster", "Versatile Trickster", "bonus", "enemy", 30, "Your spectral Mage Hand distracts a creature within 30 ft: you have advantage on attack rolls against it until the end of the turn.")
	# Panache (Swashbuckler 9th): Persuasion against the target's Insight.
	if f.has("panache"):
		mk.call("panache", "Panache", "action", "enemy", 60, "Persuasion (%s) against the Insight of a creature within 60 ft that can hear you: for 1 minute it has disadvantage on attacks against anyone but you and can't make opportunity attacks against anyone else. Ends if your allies attack it or you end a turn more than 60 ft away." % Rules.fmt_mod(skill_bonus(c, "persuasion")))
	if f.has("elegant_maneuver") and not t.get("elegant", false):
		mk.call("elegant_maneuver", "Elegant Maneuver", "bonus", "self", 0, "Advantage on your next Acrobatics or Athletics check this turn (a grapple, shove or escape, say).")
	# Ghost Walk (Phantom 13th): 10 minutes spectral, once per long rest or by destroying a soul trinket.
	if f.has("ghost_walk") and not has_tag(c, "ghost_walk"):
		var gfree: bool = res_left(c, "ghost_walk") > 0
		mk.call("ghost_walk", "Ghost Walk", "bonus", "self", 0, "10 minutes: fly 10 ft and hover, attacks against you have disadvantage, and you can move through creatures (%s)." % ("once per long rest" if gfree else "destroys a soul trinket"))
		gate.call(gfree or int(c.get("soul_trinkets", 0)) > 0, "No use or soul trinket left")
	# --- Ranger
	if f.has("multiattack_volley"):
		var wm := best_melee(c)
		if str(c.choices.get("multiattack_volley", "whirlwind")) == "whirlwind":
			if not wm.is_empty():
				mk.call("whirlwind_attack", "Whirlwind Attack", "action", "self", 5, "A melee attack against every enemy within 5 ft.", "", 1, {"multi_atk": wm})
		else:
			var wr := _best_ranged_weapon(c)
			if not wr.is_empty():
				mk.call("volley", "Volley", "action", "point", int(wr.get("range", 80)), "A ranged attack against every enemy within 10 ft of a point you can see.", "", 1, {"multi_atk": wr, "area": {"shape": "sphere", "size": 10}})
	if f.has("writhing_tide") and not has_tag(c, "writhing_tide"):
		mk.call("writhing_tide", "Writhing Tide", "bonus", "self", 0, "Your swarm lifts you: fly 10 ft for 1 minute.", "writhing_tide")
	# Ethereal Step (Horizon Walker 7th): Etherealness until the end of the turn.
	if f.has("ethereal_step") and not has_tag(c, "ethereal_step"):
		mk.call("ethereal_step", "Ethereal Step", "bonus", "self", 0, "Step into the Ethereal Plane until the end of your turn: creatures on the map can't see, target or affect you, you move through creatures, and leaving their reach provokes nothing. You return at the end of the turn.", "ethereal_step")
	# Distant Strike (Horizon Walker 11th): with the Attack action, teleport 10 ft before each attack.
	if f.has("distant_strike") and s.in_combat:
		mk.call("distant_step", "Distant Strike: Teleport", "free", "point", 10, "Taking the Attack action: before each attack, teleport up to 10 ft to an open space you can see. Attack two different creatures and you get one more attack against a third.")
		gate.call(int(t.get("ds_steps", 0)) <= int(t.get("atk_made", 0)) and (int(t.get("attacks", 0)) > 0 or int(t.get("action", 0)) > 0), "One teleport before each attack of the Attack action")
	if f.has("misty_wanderer"):
		mk.call("misty_wanderer", "Misty Step (Misty Wanderer)", "bonus", "point", 30, "Teleport up to 30 ft without a spell slot.", "misty_wanderer")
	if f.has("primeval_awareness"):
		mk.call("primeval_awareness", "Primeval Awareness", "action", "self", 0, "Spend your lowest ranger spell slot: sense whether aberrations, celestials, dragons, elementals, fey, fiends or undead are about (anywhere on this map). Not where they are, or how many.")
		gate.call(lowest_slot(c, 1) > 0, "No spell slots left")
	if f.has("tireless"):
		mk.call("tireless", "Tireless", "action", "self", 0, "Gain 1d8 + %d temporary hit points." % int(c.mods.get("wis", 0)), "tireless")
	if f.has("hide_in_plain_sight") and not s.in_combat and not has_tag(c, "camouflage"):
		mk.call("camouflage", "Camouflage (Hide in Plain Sight)", "action", "self", 0, "Spend a minute camouflaging yourself with mud, leaves and the like: +10 to Stealth checks until you move.")
	out.append_array(_beast_master_actions(c))
	# --- Fighter
	if f.has("giants_might") and not has_tag(c, "giants_might"):
		mk.call("giants_might", "Giant's Might", "bonus", "self", 0, "1 minute: become Large, advantage on STR checks and saves, and once a turn your weapon hits deal extra damage.", "giants_might")
	# Rune Knight runes you invoke with a bonus action (Fire, Cloud and Stone are used as they come up).
	var runes: Array = Rules.runes_known(f, c.get("choices", {})) if f.has("rune_carver") else []
	if "frost" in runes and not has_tag(c, "frost_rune"):
		mk.call("frost_rune", "Invoke Frost Rune", "bonus", "self", 0, "10 minutes: +2 to Strength and Constitution checks and saving throws.", "rune_frost")
	if "hill" in runes and not has_tag(c, "hill_rune"):
		mk.call("hill_rune", "Invoke Hill Rune", "bonus", "self", 0, "1 minute: resistance to bludgeoning, piercing and slashing damage.", "rune_hill")
	if "storm" in runes and not has_tag(c, "storm_rune"):
		mk.call("storm_rune", "Invoke Storm Rune", "bonus", "self", 0, "1 minute: when another creature within 60 ft makes an attack roll or saving throw, your reaction gives it advantage or disadvantage.", "rune_storm")
	# Echo Knight.
	if f.has("manifest_echo"):
		var echoes: Array = echoes_of(c)
		var two: bool = f.has("legion_of_one")
		mk.call("manifest_echo", "Manifest Echo", "bonus", "point", 15, "An echo of yourself appears in an open space within 15 ft: AC %d, 1 HP, immune to conditions, uses your saves. Your attacks can come from its space, and you can make opportunity attacks from it. It fades when destroyed, dismissed or more than 30 ft away at the end of your turn. %s" % [14 + int(c.prof), "You can have two (Legion of One)." if two else "A new one replaces the old."])
		if not echoes.is_empty():
			mk.call("move_echo", "Move Echo", "bonus", "point", 5000, "Your echo moves up to 30 ft to the point you pick.")
			mk.call("swap_echo", "Swap with Echo", "bonus", "point", 5000, "Teleport, swapping places with your echo (pick its space). Costs 15 ft of movement.")
			gate.call(not s.in_combat or move_left(c) >= 15, "Needs 15 ft of movement")
			mk.call("dismiss_echo", "Dismiss Echo", "free", "point", 5000, "Your echo vanishes (pick its space).")
	if f.has("unleash_incarnation") and not echoes_of(c).is_empty():
		var uw: Dictionary = best_melee(c)
		if not uw.is_empty():
			mk.call("unleash_incarnation", "Unleash Incarnation", "free", "enemy", 5000, "With the Attack action: one extra melee attack from your echo's space.", "unleash_incarnation", 1, {"atk": uw, "from_echo": true})
			gate.call(not s.in_combat or (t.get("attacked", false) and not t.get("once", {}).get("unleash", false)), "Take the Attack action first (once a turn)")
	# Psi Warrior.
	if f.has("telekinetic_adept") and not has_tag(c, "psi_leap"):
		var free_leap: bool = res_left(c, "psi_leap") > 0
		mk.call("psi_leap", "Psi-Powered Leap", "bonus", "self", 0, "Fly %d ft (twice your speed) until the end of this turn (%s)." % [2 * int(c.speed), "free once per short rest" if free_leap else "spends a Psionic Energy die"])
		gate.call(free_leap or res_left(c, "psi_dice") > 0, "No uses or Psionic Energy dice left")
	if f.has("bulwark_of_force"):
		var free_b: bool = res_left(c, "bulwark_of_force") > 0
		mk.call("bulwark_of_force", "Bulwark of Force", "bonus", "self", 30, "Up to %d creatures within 30 ft (you included) gain half cover for 1 minute (%s)." % [maxi(1, int(c.mods.int)), "free once per long rest" if free_b else "spends a Psionic Energy die"])
		gate.call(free_b or res_left(c, "psi_dice") > 0, "No uses or Psionic Energy dice left")
	if f.has("telekinetic_master") and c.get("conc", {}) is Dictionary and str(c.get("conc", {}).get("spell", "")) == "telekinesis":
		var tw: Dictionary = best_melee(c)
		if not tw.is_empty():
			mk.call("telekinetic_master_strike", "Telekinetic Master Strike", "bonus", "enemy", int(tw.get("reach", 5)), "While concentrating on Telekinesis: one weapon attack as a bonus action.", "", 1, {"atk": tw})
	# --- Sorcerer
	if f.has("dragon_wings") and not has_tag(c, "wings"):
		mk.call("dragon_wings", "Dragon Wings", "bonus", "self", 0, "Sprout dragon wings: a flying speed equal to your speed.")
	if f.has("otherworldly_wings") and not has_tag(c, "wings"):
		mk.call("otherworldly_wings", "Otherworldly Wings", "bonus", "self", 0, "Spectral wings: fly 30 ft.")
	if has_tag(c, "wings"):
		mk.call("fold_wings", "Fold Wings", "bonus", "self", 0, "Dismiss your wings.")
	if f.has("unearthly_recovery"):
		mk.call("unearthly_recovery", "Unearthly Recovery", "bonus", "self", 0, "Below half HP: regain half your hit point maximum.", "unearthly_recovery")
		gate.call(c.hp < eff_max_hp(c) / 2, "Only below half your hit points")
	if f.has("warping_implosion"):
		mk.call("warping_implosion", "Warping Implosion", "action", "point", 120, "Teleport up to 120 ft; each creature within 30 ft of where you were: STR save or 3d10 force damage and pulled toward that space.", "warping_implosion")
	if f.has("shadow_walk"):
		mk.call("shadow_walk", "Shadow Walk", "bonus", "point", 120, "From dim light or darkness, teleport up to 120 ft to dim light or darkness.")
		gate.call(Lighting.level_at(self, c.pos) != Lighting.BRIGHT, "You must be in dim light or darkness")
	if f.has("tides_of_chaos"):
		mk.call("tides_of_chaos", "Tides of Chaos", "free", "self", 0, "Advantage on your next attack roll or saving throw.", "tides_of_chaos")
	if f.has("tempestuous_magic"):
		mk.call("tempestuous_magic", "Tempestuous Magic", "bonus", "point", 10, "Right after casting a spell of 1st level or higher: fly up to 10 ft without provoking opportunity attacks.")
		gate.call(t.get("cast_leveled_action", false) or t.get("cast_bonus", false), "Cast a spell of 1st level or higher first")
	out.append_array(_art_sorc_actions(c, mk, gate))
	out.append_array(_druid_monk_actions(c, mk, gate))
	out.append_array(_warlock_actions(c, mk, gate))
	# --- Warlock
	# Tentacle of the Deeps (Fathomless 1st): summon a spectral tentacle within 60 ft that strikes a creature within
	# 10 ft of it; while it lasts (1 minute) a bonus action moves it up to 30 ft and strikes again.
	if f.has("tentacle_of_the_deeps"):
		var tent: Dictionary = _tentacle_of(c)
		var tdice: String = "2d8" if int(c.class_levels.get("warlock", 1)) >= 10 else "1d8"
		if tent.is_empty():
			mk.call("tentacle_of_the_deeps", "Tentacle of the Deeps", "bonus", "enemy", 70, "Summon a spectral tentacle within 60 ft for 1 minute; it strikes a creature within 10 ft of it (melee spell attack, %s cold, speed -10 ft until your next turn)." % tdice, "tentacle_of_the_deeps")
		else:
			mk.call("tentacle_strike", "Tentacle Strike", "bonus", "enemy", 5000, "Move your tentacle up to 30 ft and strike a creature within 10 ft of it (%s cold, speed -10 ft)." % tdice)
	if f.has("indestructible_life"):
		mk.call("indestructible_life", "Indestructible Life", "bonus", "self", 0, "Regain 1d8 + %d hit points." % int(c.class_levels.get("warlock", 14)), "indestructible_life")
	if f.has("elemental_gift") and not has_tag(c, "elemental_flight"):
		mk.call("elemental_gift", "Elemental Gift: Fly", "bonus", "self", 0, "Fly 30 ft for 10 minutes.", "elemental_gift")
	# --- Wizard
	if f.has("benign_transposition"):
		mk.call("benign_transposition", "Benign Transposition", "action", "point", 30, "Teleport up to 30 ft; pick an ally's space to swap places with it.", "benign_transposition")
	if f.has("hypnotic_gaze"):
		mk.call("hypnotic_gaze", "Hypnotic Gaze", "action", "enemy", 5, "A creature within 5 ft that can see you: WIS save (DC %d) or charmed, incapacitated and speed 0 until the end of your next turn." % best_spell_dc(c))
	# The Third Eye (Divination 10th): one kind of sight until the next rest.
	if f.has("the_third_eye") and not has_tag(c, "third_eye"):
		mk.call("the_third_eye", "The Third Eye", "action", "self", 0, "Until you are incapacitated or rest, gain one: darkvision 60 ft, sight into the Ethereal Plane within 60 ft, the ability to read any language, or seeing invisible creatures within 10 ft. Once per short rest.", "the_third_eye", 1,
			{"choices": [["darkvision", "Darkvision (60 ft)"], ["invisible", "See Invisibility (within 10 ft)"], ["ethereal", "Ethereal Sight (60 ft)"], ["comprehension", "Greater Comprehension (read any language)"]], "choice_key": "eye", "choice_title": "The Third Eye: which sight?"})
	# Command Undead (Necromancy 14th).
	if f.has("command_undead"):
		mk.call("command_undead", "Command Undead", "action", "enemy", 60, "An undead you can see within 60 ft: CHA save (DC %d; advantage if its Intelligence is 8 or higher) or it turns friendly and obeys you until you use this again. One with Intelligence 12 or higher repeats the save every hour." % int(caster_entry(c, "wizard").get("dc", best_spell_dc(c))))
	# Minor Conjuration (Conjuration 2nd): an ordinary object of up to 10 lb for an hour.
	if f.has("minor_conjuration") and c.get("inventory", null) is Array:
		mk.call("minor_conjuration", "Minor Conjuration", "action", "self", 0, "Conjure an ordinary object in your hand: no more than 3 ft on a side and 10 lb, and visibly magical (it glows faintly, and no shop will buy it). It lasts 1 hour, or until you conjure another.", "", 1,
			{"choices": minor_conjuration_items(), "choice_key": "item", "choice_title": "Minor Conjuration: conjure what?"})
	# Shapechanger (Transmutation 10th): Polymorph on yourself without a slot, into a beast of CR 1 or lower.
	if f.has("shapechanger") and c.form.is_empty():
		var sforms: Array = []
		for m in Data.monsters_sorted():
			if str(m.get("type", "")) == "beast" and float(m.get("cr", 0)) <= 1.0:
				sforms.append([str(m.id), "%s (CR %s)" % [str(m.name), Data.cr_text(m.cr)]])
		mk.call("shapechanger", "Shapechanger (Polymorph)", "action", "self", 0, "Cast Polymorph on yourself without a spell slot: become a beast of challenge rating 1 or lower for up to 1 hour (concentration). Once per short rest.", "shapechanger", 1,
			{"choices": sforms, "choice_key": "form", "choice_title": "Shapechanger: which beast?"})
	# Master Transmuter (Transmutation 14th): the transmuter's stone is used up.
	if f.has("master_transmuter"):
		mk.call("mt_panacea", "Master Transmuter: Panacea", "action", "ally", 5, "Destroy your transmuter's stone: a creature you touch is rid of every curse, disease and poison and regains all its hit points. Once per long rest.", "master_transmuter")
		mk.call("mt_restore_life", "Master Transmuter: Restore Life", "action", "ally_dead", 5, "Destroy your transmuter's stone: Raise Dead on a creature you touch, without a slot or the diamond. It returns with 1 hit point. Once per long rest.", "master_transmuter", 1, {"long_dead": true})
		mk.call("mt_other", "Master Transmuter: Transformation / Youth", "action", "self", 0, "Destroy your transmuter's stone: turn one nonmagical object of up to a 5-ft cube into another of similar size and equal or lesser value (10 minutes of work), or make a creature look 3d10 years younger. The DM narrates the result. Once per long rest.", "master_transmuter", 1,
			{"choices": [["transform", "Major Transformation (an object becomes another)"], ["youth", "Restore Youth (3d10 years younger)"]], "choice_key": "mt", "choice_title": "Master Transmuter: which working?"})
	# Manifest Mind (Order of Scribes 6th).
	if f.has("manifest_mind"):
		if manifest_mind_of(c).is_empty():
			var mfree: bool = res_left(c, "manifest_mind") > 0
			mk.call("manifest_mind", "Manifest Mind", "bonus", "point", 60, "Your spellbook's mind appears in an open space within 60 ft. Wizard spells that can't reach from where you stand are cast from its space instead (%d left today), and a bonus action moves it 30 ft. %s." % [res_left(c, "mind_cast"), "Free once per long rest" if mfree else "Costs your lowest spell slot"])
			gate.call(mfree or lowest_slot(c, 1) > 0, "Used: needs a long rest or a spell slot")
		else:
			mk.call("move_mind", "Move Manifest Mind", "bonus", "point", 5000, "The spectral mind hovers up to 30 ft to an open space you or it can see. It passes through creatures, not through walls.", "", 1, {"no_los": true})
			mk.call("dismiss_mind", "Dismiss Manifest Mind", "free", "self", 0, "The spectral mind fades.")
	# Event Horizon (Graviturgy 14th).
	if f.has("event_horizon") and not has_tag(c, "event_horizon"):
		var ehfree: bool = res_left(c, "event_horizon") > 0
		mk.call("event_horizon", "Event Horizon", "action", "self", 30, "Concentration, 1 minute: each creature hostile to you that starts its turn within 30 ft makes a STR save (DC %d). On a failure it takes 2d10 force damage and its speed is 0 until its next turn; on a success, half damage and every foot it moves costs 2 extra feet. %s." % [int(caster_entry(c, "wizard").get("dc", best_spell_dc(c))), "Free once per long rest" if ehfree else "Costs a spell slot of 3rd level or higher"])
		gate.call(ehfree or lowest_slot(c, 3) > 0, "Used: needs a long rest or a spell slot of 3rd level or higher")
	# --- Bard
	if f.has("countercharm"):
		mk.call("countercharm", "Countercharm", "action", "self", 30, "Until the end of your next turn, you and allies within 30 ft have advantage on saves against being frightened or charmed.")
	if f.has("mantle_of_inspiration"):
		mk.call("mantle_of_inspiration", "Mantle of Inspiration", "bonus", "self", 60, "Spend a Bardic Inspiration: up to %d allies within 60 ft gain %d temporary HP." % [maxi(1, int(c.mods.cha)), _mantle_thp(c)], "bardic_inspiration")
	if f.has("unsettling_words"):
		mk.call("unsettling_words", "Unsettling Words", "bonus", "enemy", 60, "Spend a Bardic Inspiration: the creature subtracts the die from its next saving throw.", "bardic_inspiration")
	# --- Druid
	if f.has("spirit_totem"):
		mk.call("spirit_totem", "Spirit Totem (Bear)", "bonus", "point", 60, "A 30-ft bear spirit aura for 1 minute: allies in it gain %d temporary HP and advantage on STR checks and saves." % (5 + int(c.class_levels.get("druid", 2))), "spirit_totem", 1, {"area": {"shape": "sphere", "size": 30}})
		mk.call("spirit_totem_unicorn", "Spirit Totem (Unicorn)", "bonus", "point", 60, "A 30-ft unicorn spirit aura for 1 minute: when you heal with a spell, allies in it also regain %d HP." % int(c.class_levels.get("druid", 2)), "spirit_totem", 1, {"area": {"shape": "sphere", "size": 30}})
	return out

## Mantle of Inspiration: 5 temp HP, 8 at 5th level, 11 at 10th, 14 at 15th.
func _mantle_thp(c: Dictionary) -> int:
	var bl: int = int(c.class_levels.get("bard", 3))
	return 5 if bl < 5 else (8 if bl < 10 else (11 if bl < 15 else 14))

## The best ranged weapon attack (no spell attacks), or {}.
func _best_ranged_weapon(c: Dictionary) -> Dictionary:
	var best = {}
	var best_v = -1.0
	for a in attacks_of(c):
		if a.get("melee", true) or a.get("spell_attack", false) or a.get("cost", "attack") != "attack":
			continue
		var v = 0.0
		for d in a.get("damage", []):
			v += Dice.average(d.dice)
		if v > best_v:
			best_v = v
			best = a
	return best

func _toggle_actions(c: Dictionary) -> Array:
	var out: Array = []
	var tg: Dictionary = c.get("toggles", {})
	var f: Dictionary = c.features
	var mk = func(key: String, name: String, desc: String, value_text: String) -> Dictionary:
		return _act("tog:" + key, name, "toggle", "free", "self", 0, desc, {"cat": "toggle", "key": key, "on": _truthy(tg.get(key, false)), "value_text": value_text})
	# Inspiration (granted by the DM): spend it for advantage on the next attack, save or check.
	if c.get("inspiration", false):
		out.append(mk.call("use_insp", "Use Inspiration", "You have Inspiration. Switch this on to spend it on your next d20 roll (an attack, a saving throw or an ability check) for advantage. It stays ready until that roll.", ""))
	# Knock out instead of kill (PHB p.198): off means a creature you drop is killed, as usual.
	if c.get("kind", "") == "pc" or attacks_of(c).any(func(a): return a.get("melee", true)):
		out.append(mk.call("knockout", "Knock Out", "On: a creature you drop to 0 hit points with a melee attack is knocked out (unconscious and stable) instead of killed. Off (the default): it dies, or a character starts dying.", ""))
	if f.has("reckless_attack"):
		out.append(mk.call("reckless", "Reckless Attack", "Advantage on STR melee attacks this turn; enemies have advantage against you until your next turn.", ""))
	if f.has("divine_smite"):
		var lv: int = int(tg.get("smite", 0))
		out.append(mk.call("smite", "Divine Smite", "On your turn you choose after each melee hit (crits included) whether to smite. Arm a slot level here (click to cycle) to smite automatically on your next melee hit, such as an opportunity attack.", ("Lv %d" % lv) if lv > 0 else "off"))
	if c.get("feats", []).has("great_weapon_master"):
		out.append(mk.call("gwm", "Great Weapon Master", "-5 to hit, +10 damage with heavy melee weapons.", ""))
	if c.get("feats", []).has("sharpshooter"):
		out.append(mk.call("sharpshooter", "Sharpshooter", "-5 to hit, +10 damage with ranged weapons.", ""))
	if f.has("stunning_strike"):
		out.append(mk.call("stunning", "Stunning Strike", "On your turn you choose after each melee hit. Arm it here to spend 1 ki on your next melee hit, such as an opportunity attack: CON save or stunned.", ""))
	if f.has("combat_superiority"):
		var opts: Array = c.maneuvers.filter(func(m): return not m in ["precision", "riposte"])
		if not opts.is_empty():
			var cur: String = str(tg.get("maneuver", ""))
			out.append(mk.call("maneuver", "Maneuver", "Apply a maneuver to your next hit (click to cycle): " + ", ".join(opts), cur.capitalize() if cur != "" else "off"))
	if f.has("embodiment_of_the_law"):
		out.append(mk.call("embodiment", "Embodiment of the Law", "Cast your next enchantment spell of 1st level or higher as a bonus action (%d use%s left)." % [res_left(c, "embodiment_of_the_law"), "" if res_left(c, "embodiment_of_the_law") == 1 else "s"], ""))
	if f.has("metamagic") and not c.metamagic.is_empty():
		var cur2: String = str(tg.get("metamagic", ""))
		out.append(mk.call("metamagic", "Metamagic", "Apply metamagic to your next spell (click to cycle): " + ", ".join(c.metamagic), cur2.capitalize() if cur2 != "" else "off"))
	if f.has("gravity_well"):
		var gw: String = str(tg.get("gravity_well", ""))
		out.append(mk.call("gravity_well", "Gravity Well", "A spell you aim at a creature that hits it, or whose save it fails, moves it 5 ft. Click to cycle: push it away from you, pull it toward you, or leave it where it is.", "pull" if gw == "pull" else ("off" if gw == "off" else "push")))
	if f.has("arcane_abeyance") and res_left(c, "arcane_abeyance") > 0:
		out.append(mk.call("abeyance", "Arcane Abeyance", "Armed: the next spell you cast with a slot of 4th level or lower is frozen in a grey bead instead of taking effect. Whoever holds the bead can release the spell with an action (your save DC and attack bonus) within 1 hour. Once per short rest.", ""))
	if f.has("overchannel"):
		out.append(mk.call("overchannel", "Overchannel", "Your next damaging wizard spell of 1st-5th level deals maximum damage (free once per long rest, then 2d12 necrotic per spell level to you).", ""))
	if f.has("psychic_blades"):
		out.append(mk.call("psychic_blades", "Psychic Blades", "Spend a Bardic Inspiration on your next weapon hit (once a turn) for extra psychic damage.", ""))
	if f.has("blade_flourish"):
		var cf: String = str(tg.get("flourish", ""))
		out.append(mk.call("flourish", "Blade Flourish", "On your next weapon hit this turn, spend a Bardic Inspiration%s: add the die to the damage and Defensive (+AC), Slashing (hit another creature next to you) or Mobile (push the target). Click to cycle." % (" (a free d6 with none left: Master's Flourish)" if f.has("masters_flourish") else ""), cf.capitalize() if cf != "" else "off"))
	if f.has("one_with_the_blade"):
		out.append(mk.call("deft_strike", "Deft Strike", "On: once on each of your turns, your first hit with a kensei weapon spends 1 ki to deal an extra martial arts die (d%d) of damage." % int(c.vals.get("martial_die", 6)), ""))
	if f.has("quivering_palm"):
		out.append(mk.call("quivering", "Quivering Palm", "Spend 3 ki on your next unarmed hit to set lethal vibrations in the target; end them later with an action.", ""))
	if f.has("hurl_through_hell") and res_left(c, "hurl_through_hell") > 0:
		out.append(mk.call("hurl", "Hurl Through Hell", "Your next hit sends the target through the lower planes until the end of your next turn: 10d10 psychic when it returns (not fiends). Once per long rest.", ""))
	return out

func _unarmed(c: Dictionary) -> Dictionary:
	for a in attacks_of(c):
		if a.get("unarmed", false):
			return a
	return {"id": "unarmed", "name": "Unarmed Strike", "melee": true, "to_hit": int(c.mods.str) + int(c.prof), "damage": [{"dice": "1+%d" % int(c.mods.str), "type": "bludgeoning"}], "reach": 5, "props": [], "unarmed": true}

func _has_cannon(c: Dictionary) -> bool:
	for o in all_combatants():
		if o.get("summoner", "") == c.id and o.get("cannon", "") != "" and alive(o):
			return true
	return false

func _wild_shape_max_cr(c: Dictionary) -> float:
	var lv: int = c.class_levels.get("druid", 2)
	if c.features.has("circle_forms"):
		return maxf(1.0, float(lv / 3)) if lv >= 6 else 1.0
	return 1.0 if lv >= 8 else (0.5 if lv >= 4 else 0.25)

func wild_shape_forms(c: Dictionary) -> Array:
	var mx = _wild_shape_max_cr(c)
	var lv: int = c.class_levels.get("druid", 2)
	var out: Array = []
	for m in Data.monsters_sorted():
		if m.get("type", "") != "beast" or float(m.get("cr", 0)) > mx:
			continue
		if int(m.get("fly", 0)) > 0 and lv < 8:
			continue
		if int(m.get("swim", 0)) > 0 and int(m.get("speed", 30)) < 20 and lv < 4:
			continue
		out.append({"id": m.id, "name": "%s (CR %s)" % [m.name, Data.cr_text(m.cr)]})
	return out

# ================================================================ execute

## Turn `c` to face cell `toward` (free, no action: what a bullseye lantern's beam follows). The facing keeps the
## exact angle (a reduced [dx, dy]), not just one of eight directions. False if it can't turn or nothing changed.
func face(c: Dictionary, toward) -> bool:
	if c.is_empty() or not toward is Vector2i or not c.has("pos") or not alive(c) or c.hp <= 0 or is_incapacitated(c):
		return false
	var d: Vector2i = toward - c.pos
	if d == Vector2i.ZERO:
		return false
	var f := aim_vector(d)
	if c.get("facing", []) == f:
		return false
	c.facing = f
	return true

## [dx, dy] divided by their greatest common divisor, so the same angle always reads the same.
static func aim_vector(d: Vector2i) -> Array:
	var a := absi(d.x)
	var b := absi(d.y)
	while b != 0:
		var t := a % b
		a = b
		b = t
	a = maxi(a, 1)
	return [d.x / a, d.y / a]

## Validate and run an action. params: {targets: [ids], cell: Vector2i, slot: int, opts: {}}
func execute(cid: String, aid: String, params: Dictionary) -> bool:
	var c = C(cid)
	if c.is_empty():
		return false
	if aid == "hit_choice":
		return resolve_hit(cid, params)
	settle_pending_hit()
	# In a rest's restcasting pause, note what the spell leaves running (effects, zones, conjured items), so its
	# time can be fitted to where the caster puts it in the last hour (rest_order, applied in finish_rest).
	var rest_snap := {}
	var rest_n0 := 0
	if not resting().is_empty() and not s.in_combat and c.id in resting().get("who", []):
		rest_snap = _timed_snapshot()
		rest_n0 = resting().get("tasks", []).size()
	var done: bool = _execute(c, aid, params)
	WS.after_action(self)   # spells a Staff of Charming turns back
	settle_fliers()   # anyone knocked prone, stopped or out of flight in mid-air falls
	if not rest_snap.is_empty():
		_rest_attach(c, rest_snap, rest_n0)
	_courier_id = ""
	# A summon that was dismissed, or dropped to 0 hit points, is off the map from here on.
	purge_gone()
	return done

func _execute(c: Dictionary, aid: String, params: Dictionary) -> bool:
	_courier_id = ""
	_via_mind = false
	_via_spirit = false
	var a = find_action(c, aid)
	if a.is_empty():
		return false
	if a.kind == "toggle":
		# Reckless Attack is declared on your own turn, when you make your first attack.
		if a.key == "reckless" and s.in_combat and not c.toggles.get("reckless", false):
			if not is_turn_of(c) or c.turn.get("attacked_any", false):
				log_line("[color=#888]Reckless Attack must be declared before your first attack on your turn.[/color]")
				return false
		_toggle(c, a)
		return true
	if not a.enabled:
		log_line("[color=#888]%s can't use %s: %s[/color]" % [c.name, a.name, a.reason])
		return false
	if a.id == "ready":
		return _take_ready(c, a, params)
	# Use Guidance only reaches back to the check just made, not past another action.
	if aid != "use_guidance":
		c.erase("last_check")
	var targets: Array = []
	for tid in params.get("targets", []):
		var t = C(tid)
		if not t.is_empty():
			targets.append(t)
	var cell_v = params.get("cell", null)
	var cellp: Vector2i = cell_v if cell_v is Vector2i else c.pos
	# Facing (a bullseye lantern's beam follows it): toward the creature or point aimed at.
	var aim: Vector2i = targets[0].pos if not targets.is_empty() and targets[0].id != c.id else (cellp if cell_v is Vector2i else c.pos)
	if aim != c.pos:
		c.facing = aim_vector(aim - c.pos)
	# Range / sight validation for creature targets.
	if a.target in ["enemy", "ally", "creature", "ally_other", "ally_dead"]:
		if targets.is_empty():
			return false
		for t in targets:
			if a.target != "ally_dead" and not alive(t):
				log_line("[color=#888]%s is no longer a valid target.[/color]" % t.name)
				return false
			# Revivify only works within a minute of death; checked before the slot and diamonds are spent.
			if a.target == "ally_dead" and a.get("long_dead", false):
				# Master Transmuter's Restore Life works like Raise Dead: no one-minute limit.
				if not t.get("death", {}).get("dead", false) or t.get("dead", false):
					log_line("[color=#888]%s isn't dead.[/color]" % t.name)
					return false
			elif a.target == "ally_dead" and not revivable(t):
				log_line("[color=#888]%s can't be revived: %s[/color]" % [t.name, "it isn't dead." if not t.death.dead else "it died more than a minute ago."])
				return false
			if in_rope(c) != in_rope(t) or (in_rope(c) and not same_space(c, t)):
				log_line("[color=#888]Attacks and spells can't cross a Rope Trick entrance%s.[/color]" % (": %s has to drop down first" % c.name if in_rope(c) else ""))
				return false
			# Invoke Duplicity: a spell can be cast as though the cleric stood in a duplicate's space.
			var via_dup: bool = a.kind == "spell" and t.id != c.id and _cast_from_duplicate(c, t.pos, int(a.range), t)
			# Manifest Mind (Order of Scribes 6th): a wizard spell that can't reach from where the scribe stands is
			# cast from the spectral mind's space instead (proficiency bonus times per long rest).
			if not via_dup and a.kind == "spell" and t.id != c.id and ((int(a.range) > 0 and dist(c, t) > int(a.range)) or not los(c, t)) and _cast_from_mind(c, a, t.pos, t):
				via_dup = true
				_via_mind = true
			# Enhanced Bond (Wildfire 6th): a spell that can't reach from the druid starts from its wildfire spirit.
			if not via_dup and a.kind == "spell" and t.id != c.id and ((int(a.range) > 0 and dist(c, t) > int(a.range)) or not los(c, t)) and _cast_from_spirit(c, a, t.pos, t):
				via_dup = true
				_via_spirit = true
			# Find Familiar: a touch spell can be delivered by the familiar, with its reaction.
			if dist(c, t) > int(a.range) and int(a.range) > 0 and not via_dup:
				var courier: Dictionary = touch_courier(c, a, t)
				if not courier.is_empty():
					_courier_id = str(courier.id)
					via_dup = true
			if dist(c, t) > int(a.range) and int(a.range) > 0 and not via_dup:
				log_line("[color=#888]%s is out of range (%d ft > %d ft).[/color]" % [t.name, dist(c, t), int(a.range)])
				return false
			if t.id != c.id and not los(c, t) and not via_dup and not a.get("from_echo", false):
				log_line("[color=#888]No line of sight to %s.[/color]" % t.name)
				return false
			if t.id != c.id and sight_needed(a) and not can_see(c, t):
				log_line("[color=#888]%s can't see %s%s, and %s needs a creature you can see.[/color]" % [c.name, t.name, sight_reason(c, t), a.name])
				return false
	# From inside a Rope Trick space nothing can be aimed at the world outside.
	if rope_space(c) != "" and (a.target == "point" or (not a.get("area", {}).is_empty() and a.area.get("shape", "") != "emanation")):
		log_line("[color=#888]%s can't reach the world outside the Rope Trick space.[/color]" % c.name)
		return false
	# Chains of Carceri: Hold Monster at will, only on a celestial, fiend or elemental, and not on the same creature
	# again until a long rest.
	# Armor of Shadows: Mage Armor at will, on yourself only.
	if str(a.get("class", "")) == "invocation" and str(a.get("spell", "")) == "mage_armor" and targets.any(func(t): return t.id != c.id):
		log_line("[color=#888]Armor of Shadows casts Mage Armor on yourself only.[/color]")
		return false
	if str(a.get("class", "")) == "invocation" and str(a.get("spell", "")) == "hold_monster":
		for t in targets:
			if not str(t.get("type", "")) in ["celestial", "fiend", "elemental"]:
				log_line("[color=#888]Chains of Carceri binds only celestials, fiends and elementals.[/color]")
				return false
			if c.get("carceri", {}).has(str(t.id)):
				log_line("[color=#888]%s has already been bound by Chains of Carceri since your last long rest.[/color]" % t.name)
				return false
		if not c.get("carceri", null) is Dictionary:
			c.carceri = {}
		for t in targets:
			c.carceri[str(t.id)] = true
	# A water-only form (quipper, sea horse) needs water near the chosen point; checked before the slot is spent.
	if a.get("choice_key", "") == "form" and a.target == "point":
		var wf: Dictionary = Data.monster(str(params.get("opts", {}).get("form", "")))
		if int(wf.get("speed", 30)) <= 0 and int(wf.get("swim", 0)) > 0 and _free_spot_near(cellp, 1, true).x < 0:
			log_line("[color=#888]A %s can only live in water, and there is no water near that point.[/color]" % str(wf.get("name", "creature")).to_lower())
			return false
	var from_dup: bool = a.kind == "spell" and a.target == "point" and _cast_from_duplicate(c, cellp, int(a.range), {})
	if not from_dup and a.kind == "spell" and a.target == "point" and ((int(a.range) > 0 and dist_to_point(c, cellp, aim_area(a)) > int(a.range)) or not los_to_point(c.pos, cellp, aim_area(a))) and _cast_from_mind(c, a, cellp, {}):
		from_dup = true
		_via_mind = true
	if not from_dup and a.kind == "spell" and a.target == "point" and ((int(a.range) > 0 and dist_to_point(c, cellp, aim_area(a)) > int(a.range)) or not los_to_point(c.pos, cellp, aim_area(a))) and _cast_from_spirit(c, a, cellp, {}):
		from_dup = true
		_via_spirit = true
	if a.get("no_los", false):
		from_dup = true   # the action checks its own reach (moving the Manifest Mind)
	if a.target == "point" and int(a.range) > 0 and dist_to_point(c, cellp, aim_area(a)) > int(a.range) and not from_dup:
		log_line("[color=#888]That point is out of range.[/color]")
		return false
	if a.target == "point" and not los_to_point(c.pos, cellp, aim_area(a)) and not from_dup:
		log_line("[color=#888]No line of sight to that point.[/color]")
		return false
	# Mighty Fortress: refuse a point it can't rise on before the slot and the 500 gp go.
	if a.kind == "spell" and str(a.get("spell", "")) == "mighty_fortress":
		var mf_why: String = MapObjects.HOLD.mighty_problem(self, cellp)
		if mf_why != "":
			log_line("[color=#888]%s[/color]" % mf_why)
			return false
	match a.kind:
		"weapon":
			if targets.is_empty():
				return false
			var piece: Dictionary = Inventory.spend_ammo(c, a)
			if piece.get("none", false):
				log_line("[color=#888]%s has nothing left to shoot from the %s.[/color]" % [nm(c), str(a.atk.get("name", "weapon")).to_lower()])
				return false
			if a.get("from_echo", false) and not _echo_reach_ok(c, targets[0], a.atk):
				log_line("[color=#888]%s is out of reach of your echo.[/color]" % targets[0].name)
				return false
			pay(c, a.cost)
			var batk: Dictionary = Inventory.boost_attack(c, a.atk)   # Oil of Sharpness, Hill Giant Strength
			var wopts := {"bonus_attack": a.cost == "bonus", "ask_on_hit": true}
			var echo_at: Vector2i = echo_of(c, targets[0].pos).pos if a.get("from_echo", false) else c.pos
			# Rapid Strike (Samurai 15th): once a turn, with advantage on an attack of the Attack action, give up the
			# advantage for one more weapon attack against the same creature.
			var rapid := false
			if c.features.has("rapid_strike") and s.in_combat and is_turn_of(c) and a.cost == "attack" and not c.turn.get("once", {}).get("rapid_strike", false):
				var home: Vector2i = c.pos
				c.pos = echo_at
				var radv: int = attack_advantage(c, targets[0], bool(batk.get("melee", true)), batk)
				c.pos = home
				if radv > 0 and hostile(c, targets[0]) and fix_use(c, "rapid_strike", true, "%s attacks %s with advantage. Rapid Strike: give it up for one more attack?" % [c.name, targets[0].name]):
					if not c.turn.has("once"):
						c.turn.once = {}
					c.turn.once.rapid_strike = true
					rapid = true
					wopts.adv = -1
					log_line("%s trades advantage for speed (Rapid Strike)." % nm(c))
			var wres: Dictionary = _attack_from(c, echo_at, targets[0], batk, wopts) if a.get("from_echo", false) else _attack_with(c, targets[0], batk, wopts)
			if rapid and alive(targets[0]) and int(targets[0].hp) > 0:
				settle_pending_hit()
				_attack_from(c, echo_at, targets[0], batk, wopts)
			Inventory.note_spent(c, piece, wres.get("hit", false))
			# A thrown object leaves the hand and lands by the target (MapObjects).
			MapObjects.after_attack(self, c, a.atk, wres.get("target", targets[0]))
		"object":
			# Opened from the map (polish chat 1): what's inside goes to the loot window instead of the pack.
			if params.get("window", false):
				a = a.duplicate(true)
				a.window = true
			# What the player picked from the action's choices (Defender's shift, the Luck Blade's spell).
			if params.get("opts", null) is Dictionary and not params.opts.is_empty():
				a = a.duplicate(true)
				a.picked = params.opts
			if a.has("fast_hands"):
				var base: Dictionary = a.duplicate(true)
				base.id = str(a.fast_hands)
				base.cost = "action"
				c.turn.fast_hands_pay = true
				var fok: bool = MapObjects.execute(self, c, base, targets, cellp)
				c.turn.erase("fast_hands_pay")
				return fok
			return MapObjects.execute(self, c, a, targets, cellp)
		"multiattack":
			pay(c, a.cost)
			_multiattack(c, a.m, targets[0])
		"msave":
			pay(c, a.cost)
			_monster_save_action(c, a, targets, cellp)
		"mprotector":
			pay(c, a.cost)
			log_line("%s's cannon shimmers with protective energy." % nm(c))
			for o in allies_of(c):
				if dist(c, o) <= 10:
					grant_temp_hp(o, Dice.roll(a.m.temp_hp).total, "Protector")
		"mteleport":
			return _fiery_teleport(c, a, cellp)
		"mspecial":
			pay(c, a.cost)
			log_line("%s uses [b]%s[/b]. %s" % [nm(c), a.name, a.m.get("desc", "")])
		"spell":
			if _via_mind:
				# The scribe casts "as though in the spectral mind's space": range, cover and lines are taken from there.
				var mind_at: Vector2i = manifest_mind_of(c).pos
				var home: Vector2i = c.pos
				c.pos = mind_at
				var cast_ok: bool = _cast(c, a, targets, cellp, params)
				if c.pos == mind_at:
					c.pos = home
				_via_mind = false
				return cast_ok
			if _via_spirit:
				# Enhanced Bond: the spell originates from the wildfire spirit's space.
				var spirit: Dictionary = _wildfire_spirit_of(c)
				var home2: Vector2i = c.pos
				var from2: Vector2i = spirit.pos
				c.pos = from2
				log_line("%s's spell springs from the wildfire spirit (Enhanced Bond)." % nm(c))
				var ok2: bool = _cast(c, a, targets, cellp, params)
				if c.pos == from2:
					c.pos = home2
				_via_spirit = false
				return ok2
			return _cast(c, a, targets, cellp, params)
		"feature":
			return _feature(c, a, targets, cellp, params)
		"companion":
			return _companion_action(c, a, cellp)
		"pact":
			return _pact_action(c, a, targets)
		"legendary":
			return _legendary(c, a, targets, cellp)
		"basic":
			# Fly Up / Down: the height picked from the action's choices.
			if a.id == "fly_alt":
				var want = params.get("opts", {}).get("alt", null)
				if want == null or not fly_to_alt(c, int(str(want))):
					log_line("[color=#888]%s can't fly there.[/color]" % nm(c))
					return false
				return true
			_basic(c, a, targets, cell_v)
	return true

## The scribe's Manifest Mind: the effect holding its cell ("pos"), or {}.
func manifest_mind_of(c: Dictionary) -> Dictionary:
	for e in c.get("effects", []):
		if e.get("tag", "") == "manifest_mind" and e.get("pos", null) is Vector2i:
			return e
	return {}

## Whether wizard spell `a` can reach cell `p` (creature `t`, or {}) from `c`'s Manifest Mind: the mind is out,
## it has castings left today, and the target is in range and in line of sight of its space.
func _cast_from_mind(c: Dictionary, a: Dictionary, p: Vector2i, t: Dictionary) -> bool:
	if not c.features.has("manifest_mind") or str(a.get("class", "")) != "wizard" or a.has("bead") or res_left(c, "mind_cast") <= 0:
		return false
	var m: Dictionary = manifest_mind_of(c)
	if m.is_empty():
		return false
	var q: Vector2i = m.pos
	var rng: int = int(a.get("range", 0))
	var d: int = cheb(q, p) * 5 if t.is_empty() else dist_to_cell(t, q)
	return (rng <= 0 or d <= rng) and los_cells(q, p)

## Whether `c` can aim a spell at cell `p` (creature `t`, or {}) from one of its Invoke Duplicity duplicates:
## in range and in line of sight of a duplicate's space (and able to see `t`, if the spell needs that).
func _cast_from_duplicate(c: Dictionary, p: Vector2i, rng: int, t: Dictionary) -> bool:
	for e in c.effects:
		if e.get("tag", "") != "duplicity":
			continue
		for q in e.get("dups", []):
			if not q is Vector2i:
				continue
			var d: int = cheb(q, p) * 5 if t.is_empty() else dist_to_cell(t, q)
			if (rng <= 0 or d <= rng) and los_cells(q, p):
				return true
	return false

func _toggle(c: Dictionary, a: Dictionary) -> void:
	var tg: Dictionary = c.toggles
	match a.key:
		"smite":
			var cur = int(tg.get("smite", 0))
			var nxt = 0
			for L in range(cur + 1, 6):
				if slots_free(c, L) > 0:
					nxt = L
					break
			tg.smite = nxt
		"maneuver":
			var opts: Array = c.maneuvers.filter(func(m): return not m in ["precision", "riposte"])
			opts.push_front("")
			var i = opts.find(str(tg.get("maneuver", "")))
			tg.maneuver = opts[(i + 1) % opts.size()]
		"metamagic":
			var mm: Array = c.metamagic.duplicate()
			mm.push_front("")
			var j = mm.find(str(tg.get("metamagic", "")))
			tg.metamagic = mm[(j + 1) % mm.size()]
		"gravity_well":
			var gws: Array = ["", "pull", "off"]
			tg.gravity_well = gws[(gws.find(str(tg.get("gravity_well", ""))) + 1) % gws.size()]
		"flourish":
			var fo: Array = ["", "defensive", "slashing", "mobile"]
			tg.flourish = fo[(fo.find(str(tg.get("flourish", ""))) + 1) % fo.size()]
		"mount_mode":
			# Controlled or independent mount: the rider's call, on its own turn.
			var why: String = set_mount_mode(c, "controlled" if str(mount_of(c).get("mount_mode", "controlled")) == "independent" else "independent")
			if why != "":
				log_line("[color=#888]%s[/color]" % why)
		_:
			tg[a.key] = not tg.get(a.key, false)
			if a.key == "reckless" and tg.reckless:
				add_effect(c, {"name": "Reckless", "tag": "reckless_target", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})

func _basic(c: Dictionary, a: Dictionary, targets: Array, cell_v = null) -> void:
	var base: String = a.get("base", a.id)
	# Riding (see "companions & mounts").
	match base:
		"mount":
			mount_up(c, C(str(a.get("mount_id", ""))))
			return
		"dismount":
			dismount(c, cell_v)
			return
		"mount_dash", "mount_disengage", "mount_dodge":
			_mount_action(c, base)
			return
	if base in ["grapple", "shove"]:
		var why: String = grapple_block_reason(c, targets[0] if not targets.is_empty() else {})
		if why != "":
			log_line("[color=#888]%s can't %s: %s[/color]" % [nm(c), base, why])
			return
	if base == "stabilize" and (targets.is_empty() or not dying(targets[0]) or dist(c, targets[0]) > 5):
		stabilize_check(c, targets[0] if not targets.is_empty() else {})
		return
	pay(c, a.cost)
	match base:
		"grapple", "shove":
			var t: Dictionary = targets[0]
			var mine: Dictionary = skill_check(c, "str")
			var theirs: Dictionary = _contest_defense(t, int(mine.total) - 1)
			# Contest: the defender keeps the status quo on a tie.
			var won: bool = int(mine.total) > int(theirs.total)
			var verb: String = "grapple" if base == "grapple" else "shove"
			log_line("%s tries to %s %s (%s vs %s): %s" % [nm(c), verb, nm(t), mine.text, theirs.text, "[color=#9fe39f]success![/color]" if won else "fails."])
			if won:
				if base == "grapple":
					var e: Dictionary = add_effect(t, {"name": "Grappled", "cond": "grappled", "src": c.id, "rounds": 99, "tick_cid": c.id, "tick_on": "start",
						"escape_dc": 10 + _escape_bonus(c, "str"), "escape_contest": true})
					if not e.is_empty():
						sync_move(t)
				elif str(a.get("shove", "prone")) == "push":
					push_creature(t, center_of(c), 5)
				elif not has_cond(t, "prone"):
					add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": t.id})
		"hit_die":
			spend_hit_dice(c, 1, int(a.get("die", 0)))
		"release":
			for o in grappled_by(c):
				remove_effects_where(o, func(e): return e.get("cond", "") == "grappled" and e.has("escape_dc") and str(e.get("src", "")) == str(c.id))
				log_line("%s lets go of %s." % [nm(c), nm(o)])
				sync_move(o)
		"dash":
			if s.in_combat:
				c.turn.dashes = int(c.turn.get("dashes", 0)) + 1
				sync_move(c)
			log_line("%s dashes." % nm(c))
		"stand":
			stand_up(c)
		"drop_prone":
			if not has_cond(c, "prone"):
				add_effect(c, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
				log_line("%s drops prone%s." % [nm(c), (" in mid-air, %d ft up" % alt(c)) if alt(c) > 0 else ""])
				sync_move(c)
		"rope_in":
			enter_rope(c, rope_for(c))
		"rope_out":
			exit_rope(c)
		"escape":
			var g = escape_effect(c)
			if not g.is_empty():
				var best_ab = ""
				var bonus = -99
				for ab in _escape_abilities(g):
					var b: int = _escape_bonus(c, ab)
					if b > bonus:
						bonus = b
						best_ab = ab
				var roll: int = 0
				var dc: int = int(g.get("escape_dc", 10))
				var what = "the grapple" if g.get("cond", "") == "grappled" else str(g.get("name", "the hold"))
				var holder: Dictionary = C(str(g.get("src", "")))
				# Caustic Brew: scraping the acid off just takes the action.
				if g.get("escape_auto", false):
					roll = dc
				# Otto's Irresistible Dance: the action buys a saving throw rather than a check.
				elif g.get("escape_save", false):
					var ab: String = str(_escape_abilities(g)[0])
					roll = dc if saving_throw(c, ab, dc, C(str(g.get("src", ""))), {"spell": true}) else dc - 1
					best_ab = ab
				# A grapple made with the Grapple action: a contest against the grappler's Athletics
				# (the grappler wins ties, so the escape needs to beat its roll).
				elif g.get("escape_contest", false) and not holder.is_empty():
					roll = skill_check(c, best_ab).total
					dc = int(skill_check(holder, "str", roll - 1).total) + 1
				else:
					roll = skill_check(c, best_ab, dc - 1).total
				if roll >= dc:
					remove_effect(c, g.eid)
					log_line("%s breaks free of %s (%s %d vs DC %d)." % [nm(c), what, _escape_label(best_ab), roll, dc])
				else:
					log_line("%s struggles but can't escape %s (%d vs DC %d)." % [nm(c), what, roll, dc])
				sync_move(c)
		"disengage":
			c.turn.disengaged = true
			log_line("%s disengages." % nm(c))
		"dodge":
			add_effect(c, {"name": "Dodging", "tag": "dodge", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
			log_line("%s takes the Dodge action." % nm(c))
		"stabilize":
			stabilize_check(c, targets[0] if not targets.is_empty() else {})
		"help":
			if not targets.is_empty():
				add_effect(targets[0], {"name": "Distracted", "tag": "helped", "src": "*", "for_team": c.team, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
				log_line("%s helps an ally against %s." % [nm(c), nm(targets[0])])
		"help_check":
			if not targets.is_empty():
				give_help(c, targets[0])
		"hide":
			var hs: Dictionary = stealth_roll(c)
			if c.has("last_check"):
				c.last_check.hide = true
			_resolve_hide(c, int(hs.total), str(hs.note))
		"hide_careful":
			hide_carefully(c)
		"use_guidance":
			use_guidance_on_last(c)

## Why `c` can't take the Hide action now ("" when it can). PHB p.177: you can't hide from a creature that can
## see you clearly (EngineBase.sees_clearly). While you stay hidden your Stealth total stands ("until you are
## discovered or you stop hiding"), so there is nothing to roll again. And a creature that noticed a failed try
## knows where you are: you can't hide from it again until it loses sight of you (around a corner, into
## darkness or fog, invisible), so the check can't be rerolled on the spot until it comes up 20.
func hide_block(c: Dictionary) -> String:
	if c.get("hidden", false) and c.has("hide_total"):
		return "Already hidden: your Stealth %d stands until you're found or stop hiding" % int(c.hide_total)
	for o in enemies_of(c):
		if not conscious(o):
			continue
		var why: String = sees_clearly(o, c)
		if why != "":
			return "%s can see you clearly (%s): hiding needs heavy obscurement, three-quarters cover or more, or being out of sight" % [nm(o), why]
	for oid in c.get("hide_noticed", {}).keys():
		var o: Dictionary = C(str(oid))
		if not o.is_empty() and conscious(o) and hostile(o, c) and keeps_track(o, c):
			return "%s noticed you and is watching where you are: get out of its sight first" % nm(o)
	return ""

## The Stealth total a careful hide gives `c`: the d20 counted as a 20, plus the usual bonus (Pass without Trace...).
func careful_hide_total(c: Dictionary) -> int:
	return 20 + skill_bonus(c, "stealth")

## Why `c` can't hide carefully now ("" when it can): only out of a fight, from somewhere it could hide (hide_block),
## with no enemy keeping track of it (failing would cost something then, DMG p.237), and not when it's already
## hidden at least that well.
func careful_hide_block(c: Dictionary) -> String:
	if s.in_combat:
		return "Not in a fight: there's no time to take"
	var ht: int = careful_hide_total(c)
	if c.get("hidden", false) and c.has("hide_total"):
		if int(c.hide_total) >= ht:
			return "Already hidden with Stealth %d: taking your time can't beat that" % int(c.hide_total)
	else:
		var hb: String = hide_block(c)
		if hb != "":
			return hb
	for o in enemies_of(c):
		if conscious(o) and keeps_track(o, c):
			return "%s can see where you are: get out of its sight before you take your time" % nm(o)
	return ""

## Who a careful hide by `c` takes along: every conscious ally on its side and in its space (the party, summons,
## familiars, companions, mounts), `c` first. {"go": [creatures that can hide carefully], "skip": {id: why not}}.
func careful_hide_group(c: Dictionary) -> Dictionary:
	var go: Array = []
	var skip: Dictionary = {}
	var group: Array = [c]
	for o in allies_of(c, false):
		if conscious(o) and same_space(c, o):
			group.append(o)
	for o in group:
		var why: String = careful_hide_block(o)
		if why == "":
			go.append(o)
		else:
			skip[o.id] = why
	return {"go": go, "skip": skip}

## Hide carefully: the whole party takes the same minute (a rest in progress books it for each), then every one
## that can hide makes its Stealth check with the d20 counted as a 20. One press, everybody ready.
func hide_carefully(c: Dictionary) -> void:
	var g: Dictionary = careful_hide_group(c)
	if g.go.is_empty():
		return
	pass_time(10)
	log_line("%s takes a minute to hide carefully%s." % [nm(c), " with the party" if g.go.size() + g.skip.size() > 1 else ""])
	for o in g.go:
		_rest_spend(o, 60, "hiding carefully")
		var r: Dictionary = ability_check(o, {"skill": "stealth", "label": "Stealth (careful)", "take20": true, "log": false, "dice": o.id == c.id})
		if o.has("last_check"):
			o.last_check.hide = true
		o.hidden = false   # a fresh try: the new total replaces the old one
		_resolve_hide(o, int(r.total), " (took a minute: d20 as 20)")
	for oid in g.skip.keys():
		if str(g.skip[oid]).begins_with("Already hidden"):
			continue
		log_line("  %s stays as they are: %s." % [nm(C(str(oid))), str(g.skip[oid])])

## Whether `o` still perceives where `t` is (a line of sight, not blinded, not darkness, fog or invisibility in
## the way): cover alone doesn't make a creature that spotted you lose track of you.
func keeps_track(o: Dictionary, t: Dictionary) -> bool:
	if not o.has("pos") or not t.has("pos"):
		return false
	if has_cond(o, "blinded") and not _has_sense(o, "blindsight"):
		return false
	if has_cond(t, "invisible") and not _sees_invisible(o, t):
		return false
	return los(o, t) and not obscured_between(o, t) and not Lighting.hidden_by_dark(self, o, t)

## Hiding with a Stealth total of `roll` (PHB p.177): every conscious enemy's passive Perception (-5 in dim
## light) is the DC, except those darkness hides `c` from outright. Hide's gate (hide_block) has already
## checked nobody sees `c` clearly. Enemies whose passive Perception beats the roll notice `c` and keep track
## of it (c.hide_noticed). On a success the total is kept (c.hide_total): it is what later onlookers'
## passive Perception has to beat.
func _resolve_hide(c: Dictionary, roll: int, note: String) -> void:
	var best = 0
	var blind_to: int = 0
	var noticed: Dictionary = {}
	for o in enemies_of(c):
		# Blindsense: a rogue within 10 ft hears exactly where the hider is.
		if conscious(o) and blindsense_finds(o, c):
			log_line("%s fails to hide: %s hears exactly where they are (Blindsense)." % [nm(c), nm(o)])
			c.hide_noticed = {o.id: true}
			return
		if conscious(o):
			if Lighting.hidden_by_dark(self, o, c):
				blind_to += 1
				continue
			var pp: int = Lighting.passive_vs(self, o, c)
			best = maxi(best, pp)
			if pp > roll:
				noticed[o.id] = true
	if blind_to > 0:
		note += ", unseen in the dark by %d" % blind_to
	if roll >= best:
		c.hidden = true
		c.hide_total = roll
		c.erase("hide_noticed")
		log_line("%s hides (Stealth %d%s vs passive Perception %d)." % [nm(c), roll, note, best])
	else:
		c.hide_noticed = noticed
		log_line("%s fails to hide (Stealth %d%s vs %d): %d %s where they are." % [nm(c), roll, note, best, noticed.size(),
			"enemy notices" if noticed.size() == 1 else "enemies notice"])

## After anything moves: a creature that hid is found by an enemy that now sees it clearly (it stepped into the
## open, or the enemy came round the corner), or whose passive Perception beats the Stealth total it hid with
## (PHB p.177). Creatures marked hidden by other means (inside a Bag of Devouring, the Donjon) have no
## hide_total and are left alone. Noticed-by marks are dropped for enemies that lost track.
func check_hiders(mover: Dictionary = {}) -> void:
	for h in all_combatants():
		if h.has("hide_noticed"):
			for oid in h.hide_noticed.keys():
				var w: Dictionary = C(str(oid))
				if w.is_empty() or not conscious(w) or not keeps_track(w, h):
					h.hide_noticed.erase(oid)
			if h.hide_noticed.is_empty():
				h.erase("hide_noticed")
		if not h.get("hidden", false) or not h.has("hide_total") or not h.has("pos"):
			continue
		if not mover.is_empty() and mover.id != h.id and not hostile(mover, h):
			# An ally moving matters only if it was the larger creature a Lightfoot hid behind.
			if not h.get("tags", {}).has("naturally_stealthy"):
				continue
		for o in enemies_of(h):
			if not conscious(o):
				continue
			var why: String = sees_clearly(o, h)
			var found: bool = why != ""
			if not found and not Lighting.hidden_by_dark(self, o, h) and keeps_track(o, h) and Lighting.passive_vs(self, o, h) > int(h.hide_total):
				found = true
				why = "passive Perception %d beats Stealth %d" % [Lighting.passive_vs(self, o, h), int(h.hide_total)]
			if found:
				h.hidden = false
				h.erase("hide_total")
				h.hide_noticed = {o.id: true}
				log_line("%s is no longer hidden: %s spots them (%s)." % [nm(h), nm(o), why])
				break

## Can `c` add Guidance by hand to the last check it made (the Use Guidance action)?
func can_guide_last(c: Dictionary) -> bool:
	var lc = c.get("last_check", {})
	return has_tag(c, "guidance") and lc is Dictionary and not lc.is_empty() and not lc.get("guided", false)

## The Use Guidance action: +1d4 on the last ability check `c` made (for a player who switched the question off,
## or said no and changed their mind). A Hide is settled again with the new total; any other check just logs it,
## and the DM rules on what it changes.
func use_guidance_on_last(c: Dictionary) -> void:
	if not can_guide_last(c):
		return
	var lc: Dictionary = c.last_check
	var g: int = _spend_guidance(c)
	lc.total = int(lc.total) + g
	lc.guided = true
	var dc: int = int(lc.get("dc", 0))
	log_line("%s adds Guidance to the last %s check: now [b]%d[/b]%s" % [nm(c), str(lc.label), int(lc.total),
		("  [color=%s]%s[/color]" % ["#7fdc7f" if int(lc.total) >= dc else "#ff7f7f", "SUCCESS" if int(lc.total) >= dc else "FAIL"]) if dc > 0 else "."])
	if lc.get("hide", false) and not c.get("hidden", false):
		_resolve_hide(c, int(lc.total), " (Guidance +%d)" % g)
	elif lc.get("hide", false) and c.has("hide_total"):
		c.hide_total = int(lc.total)

# ================================================================ weapon attacks

## Why Bladesong can't start, or must end (TCoE p.76): medium or heavy armor, a shield, or a two-handed
## weapon in hand. "" when it's fine.
func bladesong_problem(c: Dictionary) -> String:
	if str(c.get("armor_cat", "")) in ["medium", "heavy"] or c.get("heavy_armor", false):
		return "Not in medium or heavy armor"
	if c.get("has_shield", false):
		return "Not with a shield"
	for o in Inventory.held(c):
		if Inventory.hands_of(o) >= 2 and "two_handed" in Data.item(str(o.get("base", o.get("id", "")))).get("props", []):
			return "Not with a two-handed weapon"
	return ""

## Fiery Teleportation (wildfire spirit): the spirit and every ally within 5 ft of it teleport (allies land beside
## it), then each creature within 5 ft of the space it left makes a DEX save or takes 1d6 + PB fire.
func _fiery_teleport(c: Dictionary, a: Dictionary, dest: Vector2i) -> bool:
	var m: Dictionary = a.m
	if not in_bounds(dest) or dest == c.pos or cheb(c.pos, dest) * 5 > int(m.get("range", 15)) or not los_cells(c.pos, dest):
		log_line("[color=#888]The spirit can only teleport to a space it can see within %d ft.[/color]" % int(m.get("range", 15)))
		return false
	if blocks_move(dest) or not creature_at(dest, c.id).is_empty():
		log_line("[color=#888]That space isn't free.[/color]")
		return false
	var from: Vector2i = c.pos
	var riders: Array = allies_of(c).filter(func(o): return o.id != c.id and alive(o) and cheb(o.pos, from) <= 1)
	pay(c, a.cost)
	teleport(c, dest)
	log_line("%s vanishes in a burst of flame and reappears %d ft away." % [nm(c), cheb(from, dest) * 5])
	for o in riders:
		var land := _free_cell_near(dest)
		if land != o.pos and teleport(o, land):
			log_line("  %s is carried along." % nm(o))
	fx("area", from, from, "#ff7a2f", [], "fire")
	for o in all_combatants():
		if o.id == c.id or not alive(o) or cheb(o.pos, from) > 1:
			continue
		var ok := saving_throw(o, "dex", int(m.get("dc", 10)), c, {"dmg_type": "fire", "magic": true})
		if not ok:
			apply_damage(o, [{"amount": Dice.roll(str(m.get("dice", "1d6"))).total, "type": "fire"}], c, {"magic": true})
	return true

## Bladesong ends when its wizard dons medium or heavy armor or a shield (Session calls this after a gear change).
func check_bladesong(c: Dictionary) -> void:
	if has_tag(c, "bladesong") and bladesong_problem(c) != "":
		remove_effects_where(c, func(e): return e.get("tag", "") == "bladesong")
		log_line("%s's Bladesong ends (%s)." % [nm(c), bladesong_problem(c).to_lower().replace("not ", "")])

func _attack_with(c: Dictionary, t: Dictionary, atk: Dictionary, opts := {}) -> Dictionary:
	var melee: bool = atk.get("melee", true)
	if str(atk.get("item", "")) == "defender" and c.get("turn", null) is Dictionary:
		c.turn.def_locked = true   # the first attack with a Defender fixes its split for the turn
	# Bladesong ends if its wizard makes a melee attack using two hands (TCoE p.76).
	if melee and atk.get("two_handed", false) and has_tag(c, "bladesong") and not atk.get("spell_attack", false):
		remove_effects_where(c, func(e): return e.get("tag", "") == "bladesong")
		log_line("%s's Bladesong ends: a two-handed attack." % nm(c))
	var to_hit = int(atk.get("to_hit", 0))
	var power = false
	var tg: Dictionary = c.get("toggles", {})
	if not atk.get("spell_attack", false):
		if tg.get("gwm", false) and melee and atk.get("heavy", false): power = true
		if tg.get("sharpshooter", false) and not melee: power = true
	var res = roll_attack(c, t, atk, {"melee": melee, "bonus": -5 if power else 0, "spell": atk.get("spell_attack", false), "fixed_target": opts.get("opportunity", false), "adv": int(opts.get("adv", 0))})
	t = res.get("target", t)
	CS.on_attack(self, c, t, atk, res)   # armory chat 14: who was struck this turn; Kas fed
	fx("slash" if melee else "bolt", c.pos, t.pos, "#ffffff" if not atk.get("spell_attack", false) else "#c8a0ff", [], _attack_sfx(atk, melee))
	if is_turn_of(c):
		c.turn.attacked_any = true
		if melee:
			c.turn.melee_targets.append(t.id)
		# Distant Strike (Horizon Walker 11th): attacks of the Attack action open a teleport before each one, and
		# attacking two different creatures earns one more attack (against a third).
		if c.get("features", {}).has("distant_strike") and not opts.get("opportunity", false) and not opts.get("bonus_attack", false):
			c.turn.atk_made = int(c.turn.get("atk_made", 0)) + 1
			if not c.turn.get("ds_targets", null) is Array:
				c.turn.ds_targets = []
			if not str(t.id) in c.turn.ds_targets:
				c.turn.ds_targets.append(str(t.id))
			if c.turn.ds_targets.size() == 2 and not c.turn.get("ds_bonus", false):
				c.turn.ds_bonus = true
				c.turn.attacks = int(c.turn.get("attacks", 0)) + 1
				log_line("%s has struck two different foes: one more attack, at a third (Distant Strike)." % nm(c))
	# Ambush Master (Scout 13th): in the first round, the first creature the scout hits is marked: attacks against it
	# have advantage until the start of the scout's next turn.
	if res.hit and c.get("features", {}).has("ambush_master") and s.in_combat and int(s.get("round", 0)) == 1 and not c.get("ambush_marked", false) and alive(t):
		c.ambush_marked = true
		add_effect(t, {"name": "Ambushed (Ambush Master)", "tag": "distracted", "src": "*", "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
		log_line("  %s is caught off guard: attacks against it have advantage until %s's next turn (Ambush Master)." % [nm(t), nm(c)])
	if not res.hit:
		_rider_on_miss(c, t, melee, atk)
		# Redirect Attack (Tipsy Sway, Drunken Master 6th): the monk turns a melee miss on someone else.
		if _tipsy_sway(c, t, atk, power, opts):
			_after_attack(c, t, res)
			return res
		# Stalker's Flurry (Gloom Stalker 11th): once a turn, a missed weapon attack of the Attack action gives one more.
		if c.get("features", {}).has("stalkers_flurry") and s.in_combat and is_turn_of(c) and not atk.get("spell_attack", false) \
				and not opts.get("opportunity", false) and not opts.get("bonus_attack", false) and _once_per_turn_free(c, "stalkers_flurry"):
			_use_once_per_turn(c, "stalkers_flurry")
			c.turn.attacks = int(c.turn.get("attacks", 0)) + 1
			log_line("%s follows the miss with another attack (Stalker's Flurry)." % nm(c))
		# Riposte.
		if melee and "riposte" in t.get("maneuvers", []) and can_react(t) and res_left(t, "superiority") > 0 and dist(t, c) <= 5:
			var ra = best_melee(t)
			if not ra.is_empty():
				spend_res(t, "superiority")
				use_reaction(t)
				log_line("%s ripostes!" % nm(t))
				var rr = roll_attack(t, c, ra, {"melee": true, "fixed_target": true})
				if rr.hit:
					var parts = weapon_damage(t, c, ra, rr, {})
					parts.append({"amount": Dice.d(int(t.vals.get("superiority_die", 8))), "type": parts[0].type if parts.size() > 0 else "slashing"})
					apply_damage(c, parts, t, {"attack": true, "melee": true, "magic": ra.get("magic", false), "crit": rr.crit})
		_after_attack(c, t, res)
		return res
	# A player making their own attack decides on Divine Smite, Stunning Strike and maneuvers
	# once they know it hit (and whether it was a crit). The damage waits for that answer.
	if interactive and opts.get("ask_on_hit", false):
		var choices: Dictionary = hit_choices(c, atk)
		if not choices.is_empty():
			var held: Dictionary = res.duplicate()
			held.erase("target")
			s.pending_hit = {"id": new_id("hit"), "cid": c.id, "tid": t.id, "atk": atk.duplicate(true), "res": held,
				"power": power, "opts": opts.duplicate(true), "choices": choices}
			redemption_broken(c, t)
			return res
	_attack_hit(c, t, atk, res, power, opts)
	_after_attack(c, t, res)
	return res

## Reactions and bookkeeping once `c`'s attack on `t` has played out (hit or miss):
##   Emissary of Redemption: attacking a creature ends the paladin's protection against it.
##   Glorious Defense: the paladin whose reaction made the attack miss strikes back (res.counter).
##   Soul of Vengeance: a creature under a Vow of Enmity that attacks draws the paladin's melee attack.
func _after_attack(c: Dictionary, t: Dictionary, res: Dictionary) -> void:
	redemption_broken(c, t)
	if res.get("hit", false):
		_rebuke_of_the_talisman(c, t)
		_monster_retaliate(t, c)
	var cid := str(res.get("counter", ""))
	if cid != "":
		var p := C(cid)
		if not p.is_empty() and alive(p) and p.hp > 0 and alive(c) and c.hp > 0:
			var w: Dictionary = best_melee(p)
			# One weapon attack against the attacker if it is in range: a melee weapon if it can reach, else a ranged one.
			if w.is_empty() or w.get("unarmed", false) or dist(p, c) > int(w.get("reach", 5)):
				w = {}
				var wr: Dictionary = _best_ranged_weapon(p)
				if not wr.is_empty() and dist(p, c) <= int(wr.get("long_range", wr.get("range", 0))):
					w = wr
			if not w.is_empty():
				log_line("%s strikes back (Glorious Defense)!" % nm(p))
				_attack_with(p, c, w, {"opportunity": true})
	_soul_of_vengeance(c)

## Soul of Vengeance (Oath of Vengeance 15th): when a creature under the paladin's Vow of Enmity makes an attack,
## the paladin can use its reaction to make a melee weapon attack against it if it is within reach.
func _soul_of_vengeance(attacker: Dictionary) -> void:
	if not alive(attacker) or attacker.hp <= 0:
		return
	for e in attacker.effects.duplicate():
		if e.get("tag", "") != "vow_of_enmity":
			continue
		var p := C(str(e.get("src", "")))
		if p.is_empty() or not p.get("features", {}).has("soul_of_vengeance") or not alive(p) or p.hp <= 0 or not can_react(p):
			continue
		var w: Dictionary = best_melee(p)
		if w.is_empty() or w.get("unarmed", false) or dist(p, attacker) > int(w.get("reach", 5)):
			continue
		if not fix_use(p, "soul_of_vengeance", true, "%s, under your Vow of Enmity, attacked. Strike it with your reaction (Soul of Vengeance)?" % attacker.name):
			continue
		use_reaction(p)
		log_line("%s answers with vengeance (Soul of Vengeance)!" % nm(p))
		_attack_with(p, attacker, w, {"opportunity": true})
		return

## What `c` could still add to a weapon hit it has just landed: smite slot levels, Stunning Strike,
## maneuvers. Options already armed with a toggle aren't offered again.
func hit_choices(c: Dictionary, atk: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if atk.get("spell_attack", false):
		return out
	var melee: bool = atk.get("melee", true)
	var tg: Dictionary = c.get("toggles", {})
	if melee and c.features.has("divine_smite") and int(tg.get("smite", 0)) == 0:
		var levels: Array = []
		for L in range(1, 10):
			if slots_free(c, L) > 0:
				levels.append(L)
		if not levels.is_empty():
			out.smite = levels
	if melee and c.features.has("stunning_strike") and not tg.get("stunning", false) and res_left(c, "ki") > 0:
		out.stunning = true
	if c.features.has("combat_superiority") and str(tg.get("maneuver", "")) == "" and res_left(c, "superiority") > 0:
		var mans: Array = c.get("maneuvers", []).filter(func(m): return not m in ["precision", "riposte"])
		if not mans.is_empty():
			out.maneuvers = mans
	# Eldritch Smite: on a pact weapon hit, once per turn, while a pact slot is free.
	if atk.get("pact", false) and "eldritch_smite" in c.get("invocations", []) and int(c.get("pact_max", 0)) - int(c.get("pact_used", 0)) > 0 \
			and _once_per_turn_free(c, "eldritch_smite"):
		out.eldritch_smite = 1 + int(c.get("pact_level", 1))
	return out

## Finish a held hit with the player's picks: {smite: slot level (0 = none), stunning: bool, maneuver: id}.
func resolve_hit(cid: String, picks: Dictionary) -> bool:
	var p: Dictionary = s.get("pending_hit", {})
	if p.is_empty() or p.cid != cid:
		return false
	s.erase("pending_hit")
	var c = C(p.cid)
	var t = C(p.tid)
	if c.is_empty() or t.is_empty():
		return false
	var ch: Dictionary = p.choices
	var tg: Dictionary = c.toggles
	var lv: int = int(picks.get("smite", 0))
	if lv > 0 and lv in ch.get("smite", []):
		tg.smite = lv
	var stun: bool = picks.get("stunning", false) and ch.get("stunning", false)
	if stun:
		tg.stunning = true
	var man: String = str(picks.get("maneuver", ""))
	if man != "" and man in ch.get("maneuvers", []):
		tg.maneuver = man
	if picks.get("eldritch_smite", false) and ch.has("eldritch_smite"):
		tg.eldritch_smite = true
	_attack_hit(c, t, p.atk, p.res, p.power, p.opts)
	tg.eldritch_smite = false
	# The talisman's rebuke and other answers to an attack (the hit was held for the player's picks).
	if p.res.get("hit", false):
		_rebuke_of_the_talisman(c, t)
	# Picks made for this hit don't carry over to the next one (a slain target never gets stunned).
	tg.smite = 0
	if stun:
		tg.stunning = false
	if man != "":
		tg.maneuver = ""
	return true

## A held hit is finished with no extras as soon as anything else happens.
func settle_pending_hit() -> void:
	var p: Dictionary = s.get("pending_hit", {})
	if not p.is_empty():
		resolve_hit(str(p.cid), {})

func _attack_hit(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, power: bool, opts: Dictionary) -> void:
	var melee: bool = atk.get("melee", true)
	var wctx = {"power": power, "opts": opts}
	var parts2 = weapon_damage(c, t, atk, res, wctx)
	# A slayer weapon against its foe, a Vicious Weapon on a 20 (Inventory).
	# Defender: the bonus moved to AC comes off the damage too.
	var shift: int = defender_shift(c, atk)
	if shift > 0 and not parts2.is_empty():
		parts2[0] = parts2[0].duplicate()
		parts2[0].amount = maxi(0, int(parts2[0].amount) - shift)
	parts2.append_array(Inventory.hit_extra(c, t, atk, res))
	# Sacred Weapon makes the paladin's weapon magical.
	var sacred: bool = has_tag(c, "sacred_weapon") and is_weapon_attack(atk)
	var dealt = apply_damage(t, parts2, c, {"attack": true, "melee": melee, "ranged_weapon": not melee and not atk.get("spell_attack", false), "magic": atk.get("magic", false) or atk.get("spell_attack", false) or sacred, "crit": res.crit, "radiant": _has_type(parts2, "radiant"), "silver": atk.get("silver", false), "ignore_resist": Inventory.ignores_resist(atk)})
	# Inspiring Smite (Oath of Glory): right after Divine Smite damage, a bonus action and Channel Divinity share
	# out temporary hit points.
	if wctx.get("divine_smite", false):
		_inspiring_smite(c)
	if res.crit and is_turn_of(c):
		c.turn.gwm_bonus = true
	if is_turn_of(c) and c.turn.get("killed", false):
		c.turn.gwm_bonus = true
	if atk.get("drain", false) and dealt > 0:
		heal_creature(c, dealt / 2, c, "Vampiric Touch")
	_on_hit_riders(c, t, atk, res, opts)
	_subclass_after_hit(c, t, atk, res, wctx, dealt)
	# Magic weapon and poison riders (Inventory: Giant Slayer, Mace of Disruption, Dagger of Venom, basic poison).
	Inventory.on_weapon_hit(self, c, t, atk, res)
	for se in wctx.get("smite_hits", []):
		_smite_rider(c, t, se)
	_opportunist(c, t)

## Subclass effects once a hit has landed (after its damage).
func _subclass_after_hit(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, wctx: Dictionary, dealt: int) -> void:
	var f: Dictionary = c.features
	var tg: Dictionary = c.get("toggles", {})
	var melee: bool = atk.get("melee", true)
	var my_turn: bool = is_turn_of(c)
	var once: Dictionary = c.get("turn", {}).get("once", {}) if c.get("turn", {}) is Dictionary else {}
	if c.get("turn", {}) is Dictionary and not c.get("turn", {}).is_empty() and not c.turn.has("once"):
		c.turn.once = once
	# Eldritch Strike (Eldritch Knight 10th): until the end of the knight's next turn, the creature it hit saves at
	# disadvantage against the next spell it casts.
	if f.has("eldritch_strike") and alive(t) and t.id != c.id and is_weapon_attack(atk):
		remove_effects_where(t, func(e): return e.get("tag", "") == "eldritch_strike" and str(e.get("src", "")) == c.id)
		add_effect(t, {"name": "Eldritch Strike", "tag": "eldritch_strike", "src": c.id, "rounds": 2 if my_turn else 1, "tick_cid": c.id, "tick_on": "end"})
	# Infectious Fury (Path of the Beast 10th): while raging, a natural-weapon hit makes the target save (WIS, DC 8 + PB
	# + CON) or, the barbarian's pick, use its reaction to attack another creature next to it (one of its own side), or
	# take 2d12 psychic damage. Proficiency bonus times per long rest.
	if atk.has("beast") and alive(t) and int(t.hp) > 0 and hostile(c, t) and fix_ready(c, "infectious_fury") \
			and fix_use(c, "infectious_fury", int(t.hp) >= 12, "%s's %s hits %s. Use Infectious Fury (WIS save, or it attacks its own ally or takes 2d12 psychic)?" % [c.name, str(atk.get("name", "natural weapon")), t.name]):
		spend_res(c, "infectious_fury")
		log_line("  %s's fury seeps into %s (Infectious Fury)." % [nm(c), nm(t)])
		if not saving_throw(t, "wis", int(c.vals.get("con_dc", 10)), c, {"magic": true}):
			var victim: Dictionary = {}
			var ta: Dictionary = best_melee(t) if can_react(t) and not is_incapacitated(t) else {}
			if not ta.is_empty():
				for o in all_combatants():
					if alive(o) and int(o.hp) > 0 and o.id != t.id and o.id != c.id and hostile(c, o) and o.has("pos") and dist(t, o) <= int(ta.get("reach", 5)):
						victim = o
						break
			if not victim.is_empty():
				use_reaction(t)
				log_line("  %s turns on %s!" % [nm(t), nm(victim)])
				_attack_with(t, victim, ta, {"opportunity": true})
			else:
				apply_damage(t, [{"amount": Dice.roll("2d12").total, "type": "psychic"}], c, {"magic": true})
	# Raging Storm (Storm Herald 14th), sea: hitting a creature in the aura (10 ft) while raging, the barbarian's
	# reaction makes it save (STR) or fall prone.
	if alive(t) and int(t.hp) > 0 and hostile(c, t) and c.has("pos") and t.has("pos") and dist(c, t) <= 10 and str(c.get("choices", {}).get("storm_aura", "desert")) == "sea" \
			and fix_ready(c, "raging_storm") and not has_cond(t, "prone") \
			and fix_use(c, "raging_storm", true, "%s hits %s in the storm. Use your reaction to knock it down with a wave (Raging Storm: STR save or prone)?" % [c.name, t.name]):
		use_reaction(c)
		log_line("  A wave crashes over %s (Raging Storm)." % nm(t))
		if not saving_throw(t, "str", int(c.vals.get("con_dc", 10)), c, {"magic": true, "cond": "prone"}):
			add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
	# Fire Rune (Rune Knight 3rd), once per short rest: +2d6 fire, and a STR save or fiery shackles restrain the
	# creature for 1 minute (2d6 fire at the start of each of its turns; it repeats the save at the end of each).
	if alive(t) and int(t.hp) > 0 and hostile(c, t) and is_weapon_attack(atk) and fix_ready(c, "fire_rune") \
			and fix_use(c, "fire_rune", int(t.hp) >= 15, "%s hits %s. Invoke the Fire Rune (+2d6 fire, STR save or restrained by fiery shackles)?" % [c.name, t.name]):
		spend_res(c, "rune_fire")
		var rdc: int = rune_dc(c)
		log_line("  %s's Fire Rune flares: fiery shackles lash at %s!" % [nm(c), nm(t)])
		apply_damage(t, [{"amount": Dice.roll("2d6", {"crit": bool(res.get("crit", false))}).total, "type": "fire"}], c, {"magic": true})
		if alive(t) and int(t.hp) > 0 and not saving_throw(t, "str", rdc, c, {"magic": true, "cond": "restrained"}):
			add_effect(t, {"name": "Fiery Shackles", "cond": "restrained", "src": c.id, "rounds": 10, "tick_cid": c.id, "dc": rdc,
				"tick_damage": {"dice": "2d6", "type": "fire", "when": "start"}, "save_ends": {"ability": "str", "dc": rdc}})
			sync_move(t)
	# Ferocious Charger (Cavalier 15th): once a turn, after moving at least 10 ft straight toward the creature, a hit
	# knocks it prone unless it makes a STR save.
	if f.has("ferocious_charger") and my_turn and alive(t) and int(t.hp) > 0 and not once.get("ferocious_charger", false) and _charged_at(c, t):
		once.ferocious_charger = true
		var fdc: int = 8 + int(c.prof) + int(c.mods.get("str", 0))
		log_line("  %s crashes into %s (Ferocious Charger)!" % [nm(c), nm(t)])
		if not has_cond(t, "prone") and not saving_throw(t, "str", fdc, c, {"cond": "prone"}):
			add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
	# Telekinetic Thrust (Psi Warrior 7th): a Psionic Strike makes the creature save (STR) or be knocked prone (beside
	# the fighter) or pushed 10 ft away (at range).
	if f.has("telekinetic_adept") and c.get("turn", {}) is Dictionary and str(c.get("turn", {}).get("tk_thrust", "")) == str(t.id):
		c.turn.erase("tk_thrust")
		if alive(t) and int(t.hp) > 0:
			var tdc: int = 8 + int(c.prof) + int(c.mods.get("int", 0))
			if not saving_throw(t, "str", tdc, c, {"magic": true}):
				if dist(c, t) <= 5:
					log_line("  The psionic blow knocks %s down (Telekinetic Thrust)." % nm(t))
					add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
				else:
					log_line("  The psionic blow hurls %s back (Telekinetic Thrust)." % nm(t))
					push_creature(t, Vector2(c.pos), 10)
	# Wails from the Grave (Phantom 3rd): after Sneak Attack, another creature within 30 ft of the target takes
	# half the Sneak Attack dice as necrotic damage (PB times per long rest).
	# Tokens of the Departed (9th): with no use left, a soul trinket can be spent instead. Death's Friend (17th): the
	# wail hits the first creature too.
	var trinket_wail: bool = res_left(c, "wails_from_the_grave") <= 0 and int(c.get("soul_trinkets", 0)) > 0 and c.features.has("tokens_of_the_departed")
	if wctx.get("sneak", false) and (res_left(c, "wails_from_the_grave") > 0 or trinket_wail):
		var wdice: String = "%dd6" % maxi(1, ceili(int(c.vals.sneak_dice) / 2.0))
		for o in enemies_of(c):
			if o.id != t.id and alive(o) and o.hp > 0 and dist(o, t) <= 30 and dist(c, o) <= 30:
				if trinket_wail:
					c.soul_trinkets = int(c.soul_trinkets) - 1
					log_line("  %s crushes a soul trinket to free its wail (%d left)." % [nm(c), int(c.soul_trinkets)])
				else:
					spend_res(c, "wails_from_the_grave")
				log_line("  A wail from the grave strikes %s." % nm(o))
				apply_damage(o, [{"amount": Dice.roll(wdice).total, "type": "necrotic"}], c, {"magic": true})
				if c.features.has("deaths_friend") and alive(t) and t.hp > 0:
					log_line("  The wail tears through %s as well (Death's Friend)." % nm(t))
					apply_damage(t, [{"amount": Dice.roll(wdice).total, "type": "necrotic"}], c, {"magic": true})
				break
	# Rend Mind (Soulknife 17th): Sneak Attack with a psychic blade: WIS save or stunned for 1 minute (once per long rest).
	if wctx.get("sneak", false) and atk.get("psychic_blade", false) and res_left(c, "rend_mind") > 0 and alive(t):
		spend_res(c, "rend_mind")
		var dc: int = 8 + int(c.prof) + int(c.mods.dex)
		if not saving_throw(t, "wis", dc, c, {}):
			add_effect(t, {"name": "Rend Mind", "cond": "stunned", "src": c.id, "rounds": 10, "tick_cid": c.id, "save_ends": {"ability": "wis", "dc": dc}})
	# Form of the Beast: a bite heals PB once a turn while below half HP.
	if str(atk.get("beast", "")) == "bite" and my_turn and not once.get("beast_bite", false) and c.hp < eff_max_hp(c) / 2:
		once.beast_bite = true
		heal_creature(c, int(c.prof), c, "Bite")
	# Blade Flourish effects (the die was added to the damage in _subclass_riders).
	var fl: Dictionary = c.get("turn", {}).get("flourish", {}) if c.get("turn", {}) is Dictionary else {}
	if not fl.is_empty() and str(fl.get("tid", "")) == t.id:
		c.turn.erase("flourish")
		var fv: int = int(fl.value)
		match str(fl.kind):
			"defensive":
				add_effect(c, {"name": "Defensive Flourish", "src": c.id, "mods": {"ac": fv}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
			"slashing":
				for o in enemies_of(c):
					if o.id != t.id and alive(o) and dist(c, o) <= 5:
						apply_damage(o, [{"amount": fv, "type": str(atk.damage[0].type)}], c, {"magic": atk.get("magic", false)})
						break
			"mobile":
				if alive(t) and size_rank(t) <= 3:
					push_creature(t, center_of(c), 5 + fv - fv % 5)
	# Unwavering Mark (Cavalier 3rd): a melee hit marks the target until the end of the cavalier's next turn.
	if f.has("unwavering_mark") and melee and alive(t) and hostile(c, t):
		add_effect(t, {"name": "Unwavering Mark", "tag": "unwavering_mark", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
	# Agile Parry (Kensei 3rd): an unarmed strike on its turn gives +2 AC until the start of its next turn.
	if f.has("path_of_the_kensei") and atk.get("unarmed", false) and my_turn:
		add_effect(c, {"name": "Agile Parry", "src": c.id, "mods": {"ac": 2}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	# Quivering Palm (Open Hand 17th), armed: 3 ki set lethal vibrations in the target.
	if tg.get("quivering", false) and atk.get("unarmed", false) and f.has("quivering_palm") and res_left(c, "ki") >= 3 and alive(t):
		spend_res(c, "ki", 3)
		tg.quivering = false
		for o in all_combatants():
			o.erase("qp_by")
		t.qp_by = c.id
		log_line("  %s sets deadly vibrations in %s's body (Quivering Palm)." % [nm(c), nm(t)])
	# Physician's Touch (Mercy 6th): Hand of Harm also poisons until the end of the monk's next turn.
	if c.get("turn", {}).get("harm_hit", false) and f.has("physicians_touch") and alive(t):
		c.turn.harm_hit = false
		add_effect(t, {"name": "Hand of Harm", "cond": "poisoned", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
	# Hurl Through Hell (Fiend 14th), armed: the target vanishes into the lower planes until the end of the warlock's
	# next turn, then returns and takes 10d10 psychic damage unless it is a fiend.
	if tg.get("hurl", false) and res_left(c, "hurl_through_hell") > 0 and alive(t) and hostile(c, t):
		spend_res(c, "hurl_through_hell")
		tg.hurl = false
		log_line("  %s hurls %s through the lower planes!" % [nm(c), nm(t)])
		add_effect(t, {"name": "Hurled Through Hell", "cond": "banished", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end",
			"on_end_damage": {"dice": "10d10", "type": "psychic", "not_type": "fiend"}, "home": t.pos})
	# Form of the Beast claws: once a turn, attacking with the claws gives one more claw attack.
	if str(atk.get("beast", "")) == "claws" and my_turn and not once.get("beast_claws", false) and alive(t) and t.hp > 0:
		once.beast_claws = true
		log_line("%s rakes again with its claws." % nm(c))
		_attack_with(c, t, atk, {"bonus_attack": true})

## Inspiring Smite (Oath of Glory 3rd, Channel Divinity): immediately after dealing Divine Smite damage, the paladin
## uses a bonus action to share 2d8 + paladin level temporary HP among creatures of its choice within 30 ft (itself
## included). The game spreads it over the most hurt allies, as evenly as it can (temporary HP don't stack).
func _inspiring_smite(c: Dictionary) -> void:
	if not c.features.has("inspiring_smite") or res_left(c, "channel_divinity") <= 0 or not is_turn_of(c) or not can_pay(c, "bonus"):
		return
	var pool := allies_of(c).filter(func(o): return alive(o) and o.hp > 0 and dist(c, o) <= 30)
	if pool.is_empty():
		return
	if not fix_use(c, "inspiring_smite", true, "You smote with divine power. Use a bonus action and Channel Divinity for Inspiring Smite (2d8 + %d temporary HP shared within 30 ft)?" % int(c.class_levels.get("paladin", 3))):
		return
	spend_res(c, "channel_divinity")
	pay(c, "bonus")
	var total: int = Dice.roll("2d8").total + int(c.class_levels.get("paladin", 3))
	pool.sort_custom(func(x, y): return float(x.hp) / maxf(1.0, float(eff_max_hp(x))) < float(y.hp) / maxf(1.0, float(eff_max_hp(y))))
	# Up to four creatures, each getting at least 5.
	var n: int = clampi(total / 5, 1, mini(4, pool.size()))
	log_line("%s's smite inspires the party (%d temporary HP)." % [nm(c), total])
	for i in n:
		var share: int = total / n + (1 if i < total % n else 0)
		grant_temp_hp(pool[i], share, "Inspiring Smite")

## Riders that are spent even when the weapon attack misses:
##   spent_on_miss: Zephyr Strike's one charged attack.
##   on_miss: Lightning Arrow still deals half its damage to the target and bursts.
func _rider_on_miss(c: Dictionary, t: Dictionary, melee: bool, atk: Dictionary) -> void:
	if atk.get("spell_attack", false):
		return
	for e in c.effects.duplicate():
		if not e.get("one_hit", false) or (melee and e.get("ranged_only", false)) or (not melee and e.get("melee_only", false)):
			continue
		var om = e.get("on_miss", null)
		if e.get("spent_on_miss", false) and not om is Dictionary:
			c.effects.erase(e)
			continue
		if not om is Dictionary:
			continue
		c.effects.erase(e)
		var ex = e.get("mods", {}).get("extra_damage", null)
		if om.get("half_extra", false) and ex is Dictionary and alive(t):
			apply_damage(t, [{"amount": Dice.roll(str(ex.dice)).total / 2, "type": str(ex.type)}], c, {"spell": true})
		var oh = e.get("on_hit", {})
		if oh is Dictionary and oh.get("burst", null) is Dictionary:
			_burst(c, str(e.get("spell", "")), t.pos, oh.burst, int(e.get("dc", best_spell_dc(c))), int(e.get("upl", 0)))
		if e.get("conc", false) and c.conc.get("spell", "") == e.get("spell", ""):
			end_concentration(c, true)

## What a smite does beyond its damage (effect key "on_hit"), once it has landed:
##   save + push / condition (Thunderous Smite: pushed 10 ft and prone; Wrathful Smite: frightened,
##   shaken off with a WIS check as an action), or tick_damage (Searing Smite's flames).
## A rider that lasts keeps the caster's concentration; otherwise the spell ends here.
func _smite_rider(c: Dictionary, t: Dictionary, e: Dictionary) -> void:
	var oh: Dictionary = e.on_hit
	var dc: int = int(e.get("dc", best_spell_dc(c)))
	var lasting = false
	var rounds: int = maxi(1, int(e.get("rounds", 10)))
	# Hail of Thorns / Lightning Arrow: the shot bursts around the target.
	if oh.get("burst", null) is Dictionary:
		_burst(c, str(e.get("spell", "")), t.pos, oh.burst, dc, int(e.get("upl", 0)))
	# Banishing Smite: a target left at 50 HP or fewer is banished while the caster concentrates.
	if int(oh.get("banish_below", 0)) > 0 and alive(t) and t.hp > 0 and t.hp <= int(oh.banish_below):
		add_effect(t, {"name": "Banished", "cond": "banished", "src": c.id, "spell": e.get("spell", ""), "conc": true, "rounds": rounds, "tick_cid": c.id})
		log_line("  %s is banished!" % nm(t))
		lasting = true
	if alive(t):
		var failed = true
		if oh.has("save"):
			failed = not saving_throw(t, str(oh.save), dc, c, {"spell": true, "cond": str(oh.get("condition", ""))})
		# Staggering Smite: disadvantage and no reactions until the end of the target's next turn.
		if failed and oh.get("mods", null) is Dictionary:
			add_effect(t, {"name": e.get("name", "Smite"), "src": c.id, "spell": e.get("spell", ""), "mods": oh.mods.duplicate(true),
				"rounds": 2 if is_current(t) else 1, "tick_cid": t.id, "tick_on": "end"})
		if failed:
			if int(oh.get("push", 0)) > 0:
				push_creature(t, center_of(c), int(oh.push))
			var cond: String = str(oh.get("condition", ""))
			if cond != "" and alive(t):
				var ce = {"name": e.get("name", "Smite"), "cond": cond, "src": c.id, "spell": e.get("spell", ""), "conc": true,
					"rounds": rounds, "tick_cid": c.id, "tick_on": "start"}
				if cond == "prone":
					ce.name = "Prone"
					ce.conc = false
					ce.rounds = 9999
					ce.tick_cid = "none"
				if oh.get("escape", null) is Array:
					ce.escape_dc = dc
					ce.escape_with = oh.escape.duplicate()
				# Blinding Smite: the target repeats the save at the end of each of its turns.
				if oh.get("save_ends", false) and oh.has("save"):
					ce.save_ends = {"ability": str(oh.save), "dc": dc}
				if not add_effect(t, ce).is_empty() and ce.conc:
					lasting = true
		if oh.get("tick_damage", null) is Dictionary and alive(t):
			add_effect(t, {"name": e.get("name", "Smite"), "src": c.id, "spell": e.get("spell", ""), "conc": true, "rounds": rounds,
				"tick_cid": c.id, "tick_on": "start", "dc": dc, "tick_damage": oh.tick_damage.duplicate(true)})
			lasting = true
	if not lasting and e.get("conc", false) and c.conc.get("spell", "") == e.get("spell", ""):
		end_concentration(c, true)

## "Once per turn" riders (Sneak Attack, Colossus Slayer) work once on every creature's turn, so a
## rogue who sneak attacked on its own turn can do it again with an opportunity attack on the
## enemy's turn. Keyed by the turn serial; outside combat there is no turn to limit.
func _once_per_turn_free(c: Dictionary, key: String) -> bool:
	if not s.in_combat:
		return true
	return int(c.get("once_turn", {}).get(key, -1)) != int(s.get("turn_serial", 0))

func _use_once_per_turn(c: Dictionary, key: String) -> void:
	if not c.get("once_turn", null) is Dictionary:
		c.once_turn = {}
	c.once_turn[key] = int(s.get("turn_serial", 0))

## Roll weapon damage including all class/race riders. Returns [{amount, type}].
func weapon_damage(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, ctx: Dictionary) -> Array:
	var crit: bool = res.get("crit", false)
	var melee: bool = atk.get("melee", true)
	var parts: Array = []
	var gwf: bool = "great_weapon_fighting" in c.get("styles", []) and melee and atk.get("two_handed", false)
	var notes: PackedStringArray = []
	var once: Dictionary = c.get("turn", {}).get("once", {})
	var my_turn = is_turn_of(c)
	var weapon_type = "bludgeoning"
	var first = true
	var faces: Array = []  # shown in the dice tray
	for d in atk.get("damage", []):
		var r = Dice.roll(d.dice, {"crit": crit, "reroll_below": 2 if gwf else 0})
		var amt: int = r.total
		var shown: Array = r.dice
		if first:
			weapon_type = d.type
			# Savage Attacker: reroll weapon dice once per turn.
			if c.get("feats", []).has("savage_attacker") and melee and not once.get("savage", false):
				var r2 = Dice.roll(d.dice, {"crit": crit})
				if r2.total > amt:
					amt = r2.total
					shown = r2.dice
				once.savage = true
			if crit and melee and atk.has("die"):
				if c.tags.has("savage_attacks"):
					amt += Dice.roll(atk.die).total
				if int(c.vals.get("brutal_dice", 0)) > 0:
					amt += Dice.roll(Dice.times(atk.die, int(c.vals.brutal_dice))).total
		first = false
		faces.append_array(shown)
		parts.append({"amount": amt, "type": d.type})
	if parts.is_empty():
		return parts
	var crit_mult = 2 if crit else 1
	var wpn: bool = not atk.get("spell_attack", false)  # weapon-only riders skip Spiritual Weapon and other spell attacks
	var dmg_dice = func(expr: String, typ: String, label: String) -> void:
		# Destructive Wrath can max lightning or thunder dice (Divine Strike of a Tempest cleric).
		var maxit: bool = typ in ["lightning", "thunder"] and destructive_wrath_ok(c, expr, crit)
		var rr: Dictionary = Dice.roll(expr, {"crit": crit, "max": maxit})
		var amt: int = rr.total
		faces.append_array(rr.dice)
		parts.append({"amount": amt, "type": typ})
		notes.append("%s %d" % [label, amt])
	# Rage.
	if has_tag(c, "rage") and melee and wpn and atk.get("ability", "str") == "str":
		parts[0].amount += int(c.vals.get("rage_damage", 2))
	if ctx.get("power", false):
		parts[0].amount += 10
		notes.append("power attack +10")
	# Sneak Attack. Sudden Strike (Scout 17th): its bonus attack can Sneak Attack again, on a creature not yet
	# Sneak Attacked this turn.
	var sneak_key := "sneak"
	if not _once_per_turn_free(c, "sneak") and atk.get("sudden_strike", false) and _once_per_turn_free(c, "sneak2") \
			and str(c.get("turn", {}).get("sneak_target", "")) != str(t.id):
		sneak_key = "sneak2"
	if int(c.vals.get("sneak_dice", 0)) > 0 and (atk.get("finesse", false) or (not melee and not atk.get("thrown", false))) and _once_per_turn_free(c, sneak_key) and not atk.get("spell_attack", false):
		var ok: bool = res.get("adv", 0) > 0
		if res.get("adv", 0) >= 0 and not ok:
			for o in allies_of(c, false):
				if conscious(o) and dist(o, t) <= 5:
					ok = true
					break
			if not ok and c.features.has("rakish_audacity") and dist(c, t) <= 5:
				var alone = true
				for o in all_combatants():
					if o.id != c.id and o.id != t.id and alive(o) and dist(o, c) <= 5:
						alone = false
				ok = alone
		if ok:
			_use_once_per_turn(c, sneak_key)
			if c.get("turn", {}) is Dictionary and sneak_key == "sneak":
				c.turn.sneak_target = str(t.id)
			dmg_dice.call("%dd6" % int(c.vals.sneak_dice), weapon_type, "Sneak Attack")
			ctx.sneak = true
	# Divine Smite (toggle, consumed on use).
	var smite_lv = int(c.get("toggles", {}).get("smite", 0))
	if smite_lv > 0 and melee and not atk.get("spell_attack", false):
		var lv = smite_lv if slots_free(c, smite_lv) > 0 else lowest_slot(c, smite_lv)
		if lv > 0 and spend_slot(c, lv):
			var n = mini(5, 1 + lv) + (1 if t.get("type", "") in ["undead", "fiend"] else 0)
			dmg_dice.call("%dd8" % n, "radiant", "Divine Smite")
			ctx.divine_smite = true
			fx("burst", t.pos, t.pos, "#fff2a8")
		c.toggles.smite = 0
	if c.features.has("improved_divine_smite") and melee and wpn:
		dmg_dice.call("1d8", "radiant", "Improved Smite")
	# Divine Strike.
	for f in ["divine_strike_radiant", "divine_strike_thunder", "divine_strike_poison", "divine_strike_fire", "divine_strike_psychic", "divine_strike_weapon"]:
		# "Once on each of your turns": not on an opportunity attack during someone else's turn.
		if c.features.has(f) and my_turn and not once.get("divine_strike", false) and not atk.get("spell_attack", false):
			once.divine_strike = true
			var typ: String = weapon_type if f == "divine_strike_weapon" else f.replace("divine_strike_", "")
			dmg_dice.call("%dd8" % int(c.vals.get("divine_strike_dice", 1)), typ, "Divine Strike")
			# Order's Wrath (Order Domain 17th): the struck creature is cursed until the start of the cleric's
			# next turn; the next ally to hit it deals 2d8 psychic more.
			if c.features.has("orders_wrath") and alive(t):
				add_effect(t, {"name": "Order's Wrath", "tag": "orders_wrath", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	if c.features.has("divine_fury") and has_tag(c, "rage") and wpn and my_turn and not once.get("divine_fury", false):
		once.divine_fury = true
		dmg_dice.call("1d6+%d" % (c.class_levels.get("barbarian", 3) / 2), "radiant", "Divine Fury")
	var ff_dice: String = favored_foe_hit(c, t, my_turn, once)
	if ff_dice != "":
		dmg_dice.call(ff_dice, weapon_type, "Favored Foe")
	if c.features.has("colossus_slayer") and wpn and t.hp < t.max_hp and _once_per_turn_free(c, "colossus"):
		_use_once_per_turn(c, "colossus")
		dmg_dice.call("1d8", weapon_type, "Colossus Slayer")
	if c.features.has("dreadful_strikes") and wpn and not once.get("dreadful_" + t.id, false):
		once["dreadful_" + t.id] = true
		dmg_dice.call("1d4" if c.class_levels.get("ranger", 3) < 11 else "1d6", "psychic", "Dreadful Strikes")
	if c.features.has("gathered_swarm") and wpn and not once.get("swarm", false):
		once.swarm = true
		# Mighty Swarm (Swarmkeeper 11th): the swarm deals 1d8, and its push knocks a Large or smaller creature prone.
		# The game sends the swarm to trip a foe that allies are fighting hand to hand (no push, so it stays in reach).
		var mighty: bool = c.features.has("mighty_swarm")
		var trip: bool = mighty and alive(t) and hostile(c, t) and size_rank(t) <= 3 and not has_cond(t, "prone") \
				and allies_of(c, false).any(func(o): return conscious(o) and dist(o, t) <= 5)
		if trip:
			log_line("  %s's swarm swirls around %s's legs (Mighty Swarm)." % [nm(c), nm(t)])
			if not saving_throw(t, "str", best_spell_dc(c), c, {"magic": true, "cond": "prone"}):
				add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
				log_line("  %s is knocked prone." % nm(t))
		else:
			dmg_dice.call("1d8" if mighty else "1d6", "piercing", "Gathered Swarm")
	if c.get("turn", {}).get("ambush_extra", false) and not once.get("ambush", false) and int(c.turn.attacks) == 0:
		once.ambush = true
		dmg_dice.call("1d8", weapon_type, "Dread Ambusher")
	for rp in _subclass_riders(c, t, atk, res, crit, weapon_type, once, my_turn, wpn, melee):
		faces.append_array(rp.get("faces", []))
		parts.append({"amount": int(rp.amount), "type": str(rp.type)})
		notes.append("%s %d" % [rp.label, int(rp.amount)])
	for rp in _caster_riders(c, t, "spell_attack" if atk.get("spell_attack", false) else "weapon", crit, weapon_type):
		parts.append(rp)
		notes.append("%s %d" % [rp.label, rp.amount])
	var ow: int = orders_wrath_bonus(c, t, crit)
	if ow > 0:
		parts.append({"amount": ow, "type": "psychic"})
		notes.append("Order's Wrath %d" % ow)
	for e in t.effects:
		var tag: String = e.get("tag", "")
		if e.get("src", "") != c.id:
			continue
		if tag == "hexblade_curse":
			parts.append({"amount": int(c.prof), "type": weapon_type})
		elif tag == "planar_mark" and not once.get("planar", false) and not atk.get("spell_attack", false):
			once.planar = true
			dmg_dice.call("1d8" if c.class_levels.get("ranger", 3) < 11 else "2d8", "force", "Planar Warrior")
	for e in c.effects.duplicate():
		var ex = e.get("mods", {}).get("extra_damage", null)
		var has_dmg: bool = ex is Dictionary and not ex.is_empty()
		# A rider with no damage of its own still fires on the hit (Hail of Thorns' burst).
		var bare_rider: bool = not has_dmg and e.get("one_hit", false) and e.get("on_hit", null) is Dictionary
		# Smites, Divine Favor, Magic Weapon... ride on weapon attacks, not on spell attacks.
		if (has_dmg or bare_rider) and not atk.get("spell_attack", false):
			if melee and e.get("ranged_only", false):
				continue
			if not melee and e.get("melee_only", false):
				continue
			# Spirit Shroud: only against creatures within 10 ft.
			if int(e.get("within", 0)) > 0 and dist(c, t) > int(e.within):
				continue
			if has_dmg:
				dmg_dice.call(ex.dice, ex.type, e.get("name", "bonus"))
				_shroud_no_heal(c, t, e)
			if e.get("spell", "").ends_with("_smite") or e.get("one_hit", false):
				c.effects.erase(e)
				if e.get("on_hit", null) is Dictionary:
					# The smite's push, fear or flames land after the damage (see _smite_rider);
					# the spell's concentration carries a lasting rider.
					if not ctx.has("smite_hits"):
						ctx.smite_hits = []
					ctx.smite_hits.append(e)
				elif e.get("conc", false) and not e.get("keep_conc", false):
					end_concentration(c, true)
	if has_tag(c, "symbiotic") and melee and wpn:
		dmg_dice.call("1d6", "necrotic", "Symbiotic Entity")
	if has_tag(c, "radiant_soul") and not once.get("radiant_soul", false):
		once.radiant_soul = true
		parts.append({"amount": int(c.level), "type": "radiant"})
	if c.tags.has("fury_of_the_small") and t.sz > c.sz and res_left(c, "fury_of_the_small") > 0:
		spend_res(c, "fury_of_the_small")
		parts.append({"amount": int(c.level), "type": weapon_type})
		notes.append("Fury of the Small")
	if c.tags.has("surprise_attack") and s.round <= 1 and not t.get("acted", false) and not once.get("surprise", false):
		once.surprise = true
		dmg_dice.call("2d6", weapon_type, "Surprise Attack")
	if c.features.has("arcane_jolt") and atk.get("magic", false) and not once.get("jolt", false) and res_left(c, "arcane_jolt") > 0 and not atk.get("spell_attack", false):
		once.jolt = true
		spend_res(c, "arcane_jolt")
		# Improved Defender (Battle Smith 15th): 4d6.
		dmg_dice.call("4d6" if c.features.has("improved_defender") else "2d6", "force", "Arcane Jolt")
	if atk.get("launcher", false) and not once.get("launcher", false):
		once.launcher = true
		dmg_dice.call("1d6", "lightning", "Lightning Launcher")
	# Perfected Armor (Infiltrator 15th): the launcher leaves its target glowing until the start of the armorer's next
	# turn; the next attack against it has advantage and deals 1d6 lightning more (EngineBase._roll_attack_at).
	if atk.get("launcher", false) and c.features.has("perfected_armor") and str(c.get("choices", {}).get("armor_model", "guardian")) == "infiltrator" and alive(t):
		remove_effects_where(t, func(e): return e.get("tag", "") == "infil_glow")
		add_effect(t, {"name": "Glowing (Perfected Armor)", "tag": "infil_glow", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	if str(t.get("glow_bonus", "")) == str(c.id):
		t.erase("glow_bonus")
		dmg_dice.call("1d6", "lightning", "Perfected Armor")
	# Lifedrinker: the pact weapon deals extra necrotic damage equal to Charisma (minimum 1).
	if "lifedrinker" in c.get("invocations", []) and atk.get("pact", false) and c.class_levels.get("warlock", 0) >= 12:
		parts.append({"amount": maxi(1, int(c.mods.cha)), "type": "necrotic"})
	# Eldritch Smite (picked after the hit): a pact slot for 1d8 force + 1d8 per slot level, and a Huge or smaller
	# target is knocked prone. Once per turn.
	if c.get("toggles", {}).get("eldritch_smite", false):
		c.toggles.eldritch_smite = false
		if atk.get("pact", false) and int(c.get("pact_max", 0)) - int(c.get("pact_used", 0)) > 0 and _once_per_turn_free(c, "eldritch_smite"):
			_use_once_per_turn(c, "eldritch_smite")
			c.pact_used = int(c.pact_used) + 1
			dmg_dice.call("%dd8" % (1 + int(c.pact_level)), "force", "Eldritch Smite")
			if size_rank(t) <= size_rank({"size": "huge"}) and alive(t):
				add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": t.id})
				log_line("  %s is knocked prone (Eldritch Smite)." % nm(t))
	# Maneuver dice.
	var man: String = str(c.get("toggles", {}).get("maneuver", ""))
	if man != "" and res_left(c, "superiority") > 0 and not atk.get("spell_attack", false):
		spend_res(c, "superiority")
		dmg_dice.call("1d%d" % int(c.vals.get("superiority_die", 8)), weapon_type, man.capitalize() + " Attack")
		c.turn["pending_maneuver"] = man
		c.toggles.maneuver = ""
	# Hand of Harm (once per turn, monk unarmed).
	# Flurry of Healing and Harm (Mercy 11th): on a Flurry of Blows strike it costs no ki.
	var free_harm: bool = c.features.has("flurry_of_healing_and_harm") and bool(ctx.get("opts", {}).get("flurry", false))
	if c.features.has("hand_of_harm") and atk.get("unarmed", false) and not once.get("harm", false) and (free_harm or res_left(c, "ki") >= 2):
		once.harm = true
		c.turn.harm_hit = true
		if not free_harm:
			spend_res(c, "ki")
		dmg_dice.call("1d%d+%d" % [int(c.vals.martial_die), int(c.mods.wis)], "necrotic", "Hand of Harm" + (" (free: Flurry of Healing and Harm)" if free_harm else ""))
	# Deft Strike (One with the Blade, Kensei 6th): once a turn, 1 ki adds a martial arts die to a kensei weapon hit.
	# Armed with its toggle; a character the game plays uses it while 3 or more ki are left.
	if atk.get("kensei", false) and c.features.has("one_with_the_blade") and not once.get("deft_strike", false) and res_left(c, "ki") >= 1 \
			and (bool(c.get("toggles", {}).get("deft_strike", false)) or (c.get("ai", false) and res_left(c, "ki") >= 3)):
		once.deft_strike = true
		spend_res(c, "ki")
		dmg_dice.call("1d%d" % int(c.vals.martial_die), weapon_type, "Deft Strike")
	# Monster on-hit extra damage (no save).
	var oh: Dictionary = atk.get("on_hit", {})
	if not oh.is_empty() and oh.has("damage") and not oh.has("save"):
		for d in oh.damage:
			dmg_dice.call(d.dice, d.type, "")
	# Reduce (Enlarge/Reduce): the weapon deals 1d4 less damage (minimum 1).
	if wpn and not parts.is_empty():
		for pen in mod_list(c, "weapon_damage_penalty"):
			parts[0].amount = maxi(1, int(parts[0].amount) - Dice.roll(str(pen)).total)
	# Death Strike (Assassin 17th): a creature that hasn't acted yet in the first round makes a CON save
	# (DC 8 + DEX + PB) or takes double damage.
	if c.features.has("death_strike") and wpn and s.round <= 1 and not t.get("acted", false) and not once.get("death_strike", false):
		once.death_strike = true
		if not saving_throw(t, "con", 8 + int(c.prof) + int(c.mods.dex), c, {}):
			for p in parts:
				p.amount = int(p.amount) * 2
			notes.append("Death Strike: double damage")
	# Ray of Enfeeblement: half damage with Strength-based weapon attacks.
	if wpn and mod_any(c, "half_str_damage") and str(atk.get("ability", "str" if melee else "dex")) == "str":
		for p in parts:
			p.amount = int(p.amount) / 2
		notes.append("enfeebled: half damage")
	_damage_dice_event(c, t, faces, parts, crit)
	if not notes.is_empty():
		log_line("    (%s)" % ", ".join(notes))
	return parts

## Subclass extra damage on a hit (weapon_damage). Each entry: {amount, type, label, faces}.
func _subclass_riders(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, crit: bool, wtype: String, once: Dictionary, my_turn: bool, wpn: bool, melee: bool) -> Array:
	var out: Array = Inventory.TC.hit_riders(self, c, atk, crit, wpn, melee)   # Blood Fury, Eldritch Claw, Baba Yaga's pestle
	var f: Dictionary = c.features
	var tg: Dictionary = c.get("toggles", {})
	var roll = func(expr: String, typ: String, label: String) -> void:
		var rr: Dictionary = Dice.roll(expr, {"crit": crit})
		out.append({"amount": int(rr.total), "type": typ, "label": label, "faces": rr.dice})
	var flat = func(n: int, typ: String, label: String) -> void:
		if n > 0:
			out.append({"amount": n, "type": typ, "label": label, "faces": []})
	# Song of Victory (Bladesinging 14th): + INT to melee weapon damage while the Bladesong lasts.
	if f.has("song_of_victory") and has_tag(c, "bladesong") and melee and wpn:
		flat.call(maxi(1, int(c.mods.int)), wtype, "Song of Victory")
	# Genie's Wrath (Genie 1st): once on each of its turns, + PB damage of the patron's type.
	if f.has("genies_wrath") and my_turn and not once.get("genie", false):
		once.genie = true
		flat.call(int(c.prof), str(Rules.GENIE_TYPES.get(str(c.choices.get("genie_kind", "efreeti")), "fire")), "Genie's Wrath")
	# Call the Hunt (Path of the Beast 14th): once on each of its turns, a creature the raging barbarian called adds 1d6.
	if my_turn and not once.get("call_the_hunt", false):
		for e in c.get("effects", []):
			if e.get("tag", "") == "call_the_hunt" and has_tag(C(str(e.get("src", ""))), "rage"):
				once.call_the_hunt = true
				roll.call("1d6", wtype, "Call the Hunt")
				break
	if not wpn:
		return out
	# Foe Slayer (ranger 20th): once on each of its turns, + WIS to the damage.
	if f.has("foe_slayer") and my_turn and not once.get("foe_slayer", false) and hostile(c, t):
		once.foe_slayer = true
		flat.call(maxi(0, int(c.mods.wis)), wtype, "Foe Slayer")
	# Giant's Might (Rune Knight 3rd): once on each turn, +1d6 (1d8 at 10th, 1d10 at 18th).
	if has_tag(c, "giants_might") and not once.get("giants_might", false):
		once.giants_might = true
		var fl: int = int(c.class_levels.get("fighter", 3))
		roll.call("1d6" if fl < 10 else ("1d8" if fl < 18 else "1d10"), wtype, "Giant's Might")
	# Psionic Strike (Psi Warrior 3rd): once on each turn, a Psionic Energy die + INT force to a target within 30 ft.
	# Spent automatically while at least one die stays back for Protective Field.
	if f.has("psionic_power") and not once.get("psionic_strike", false) and res_left(c, "psi_dice") >= 2 and dist(c, t) <= 30:
		once.psionic_strike = true
		spend_res(c, "psi_dice")
		if f.has("telekinetic_adept") and c.get("turn", {}) is Dictionary and not c.turn.is_empty():
			c.turn.tk_thrust = str(t.id)
		roll.call("1d%d+%d" % [int(c.vals.get("psi_die", 6)), maxi(1, int(c.mods.int))], "force", "Psionic Strike")
	# Empowered Arms (Body of the Astral Self 17th): once on each turn, + a martial arts die with the astral arms.
	if atk.get("astral", false) and f.has("body_of_the_astral_self") and not once.get("empowered_arms", false):
		once.empowered_arms = true
		roll.call("1d%d" % int(c.vals.get("martial_die", 10)), "force", "Empowered Arms")
	# Psychic Blades (College of Whispers 3rd): spend a Bardic Inspiration once a turn for psychic damage.
	if tg.get("psychic_blades", false) and f.has("psychic_blades") and res_left(c, "bardic_inspiration") > 0 and not once.get("whisper_blades", false):
		once.whisper_blades = true
		spend_res(c, "bardic_inspiration")
		tg.psychic_blades = false
		var bl: int = int(c.class_levels.get("bard", 3))
		roll.call("%dd6" % (2 if bl < 5 else (3 if bl < 10 else (5 if bl < 15 else 8))), "psychic", "Psychic Blades")
	# Blade Flourish (College of Swords 3rd): a Bardic Inspiration die (a d6 with Master's Flourish, free) to the damage.
	var fl_kind: String = str(tg.get("flourish", ""))
	if fl_kind != "" and f.has("blade_flourish") and my_turn and not once.get("flourish", false):
		var free: bool = f.has("masters_flourish") and res_left(c, "bardic_inspiration") == 0
		if res_left(c, "bardic_inspiration") > 0 or free:
			once.flourish = true
			if not free:
				spend_res(c, "bardic_inspiration")
			tg.flourish = ""
			var die: int = 6 if free else int(c.vals.get("bardic_die", 6))
			var fv: int = Dice.d(die) * (2 if crit else 1)
			out.append({"amount": fv, "type": wtype, "label": "%s Flourish" % fl_kind.capitalize(), "faces": []})
			c.turn.flourish = {"kind": fl_kind, "value": fv, "tid": t.id}
	# Violent Attraction (Graviturgy 10th): a graviturgist's reaction adds 1d10 to an ally's weapon hit (60 ft).
	for p in allies_of(c):
		if res_left(p, "violent_attraction") > 0 and can_react(p) and dist(p, t) <= 60 and p.id != t.id and (crit or int(t.hp) <= 12):
			spend_res(p, "violent_attraction")
			use_reaction(p)
			roll.call("1d10", wtype, "%s's Violent Attraction" % p.name)
			break
	return out

## Extra damage `c` deals to `t` because of a mark or curse it placed (mods.vulnerable_to_caster).
## kind: "weapon" (weapon attack), "spell_attack" (spell attack roll), "spell" (any other damaging spell).
##   Hunter's Mark: weapon attacks only. Hex: any attack. Bestow Curse and the like: attacks and spells.
func _caster_riders(c: Dictionary, t: Dictionary, kind: String, crit: bool, weapon_type := "") -> Array:
	var out: Array = []
	if kind == "spell":
		out.append_array(Inventory.FN.caster_rider(self, c, t))   # Fulminating Treatise (armory chat 17)
	for e in t.effects:
		if e.get("src", "") != c.id:
			continue
		var v = e.get("mods", {}).get("vulnerable_to_caster", null)
		var tag: String = e.get("tag", "")
		if not v is Dictionary:
			if tag in ["hunters_mark", "hex"]:
				v = {"dice": "1d6", "type": "necrotic"}
			else:
				continue
		if tag == "hunters_mark" and kind != "weapon":
			continue
		if tag == "hex" and kind == "spell":
			continue
		var typ: String = str(v.get("type", "necrotic"))
		if tag == "hunters_mark" and weapon_type != "":
			typ = weapon_type
		var amt: int = Dice.roll(str(v.get("dice", "1d6")), {"crit": crit}).total
		var label: String = Data.spell(e.get("spell", tag)).get("name", e.get("name", "Curse"))
		out.append({"amount": amt, "type": typ, "label": label})
	return out

func _on_hit_riders(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, opts: Dictionary) -> void:
	if not alive(t):
		return
	var melee: bool = atk.get("melee", true)
	# Maneuvers.
	var man: String = c.get("turn", {}).get("pending_maneuver", "")
	if man != "":
		c.turn.pending_maneuver = ""
		var dc = int(c.vals.get("maneuver_dc", 13))
		match man:
			"trip":
				if t.sz <= 2 and not saving_throw(t, "str", dc, c):
					add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": t.id})
			"menacing":
				if not saving_throw(t, "wis", dc, c, {"cond": "frightened"}):
					add_effect(t, {"name": "Menaced", "cond": "frightened", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			"pushing":
				if t.sz <= 2 and not saving_throw(t, "str", dc, c):
					push_creature(t, center_of(c), 15)
			"goading":
				if not saving_throw(t, "wis", dc, c):
					add_effect(t, {"name": "Goaded", "tag": "goaded", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			"distracting":
				add_effect(t, {"name": "Distracted", "tag": "distracted", "src": "*", "for_team": c.team, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	# Stunning Strike.
	if melee and c.get("toggles", {}).get("stunning", false) and res_left(c, "ki") > 0:
		spend_res(c, "ki")
		c.toggles.stunning = false
		log_line("%s attempts a Stunning Strike." % nm(c))
		if not saving_throw(t, "con", int(c.vals.ki_dc), c):
			add_effect(t, {"name": "Stunned", "cond": "stunned", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
	# Open Hand Technique on flurry hits.
	if opts.get("flurry", false) and c.features.has("open_hand_technique"):
		if not saving_throw(t, "dex", int(c.vals.ki_dc), c):
			add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": t.id})
	# Rage marks.
	if c.features.has("ancestral_protectors") and has_tag(c, "rage") and not c.get("turn", {}).get("once", {}).get("ancestral", false):
		c.turn.once.ancestral = true
		add_effect(t, {"name": "Ancestral Spirits", "tag": "ancestral_mark", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	if atk.get("guardian_mark", false):
		add_effect(t, {"name": "Thunder-struck", "tag": "guardian_mark", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	if int(atk.get("push", 0)) > 0 and t.sz <= 2:
		push_creature(t, center_of(c), int(atk.push))
	# Monster on-hit conditions.
	var oh: Dictionary = atk.get("on_hit", {})
	if not oh.is_empty():
		apply_on_hit(c, t, oh, atk.get("magic", false))

## A monster attack's "on_hit" rider (a save against poison, a condition, a grab) landing on `t`. Also used by
## harvested venom on a weapon (Inventory.on_weapon_hit) and by a botched poison harvest. tick_cid: whose turns
## count the condition down (default the source's).
func apply_on_hit(c: Dictionary, t: Dictionary, oh: Dictionary, magic := false, tick_cid := "") -> void:
	if oh.is_empty():
		return
	var failed = true
	var poison: bool = str(oh.get("condition", "")) == "poisoned" or oh.get("damage", []).any(func(d): return str(d.get("type", "")) == "poison")
	if oh.has("save"):
		failed = not saving_throw(t, oh.save, int(oh.get("dc", 10)), c, {"cond": oh.get("condition", ""), "dmg_type": "poison" if poison else ""})
		if oh.has("damage"):
			var parts: Array = []
			for d in oh.damage:
				var amt: int = Dice.roll(d.dice).total
				if not failed:
					amt = amt / 2 if oh.get("half_on_save", true) else 0
				parts.append({"amount": amt, "type": d.type})
			apply_damage(t, parts, c, {"magic": magic})
	# A lycanthrope's bite (Monster Manual): a humanoid that fails is cursed with lycanthropy.
	if failed and oh.has("save") and "lycanthropy" in str(oh.get("desc", "")).to_lower() and alive(t):
		curse_lycanthropy(t, c)
	if failed and oh.get("condition", "") != "" and alive(t):
		var e = {"name": str(oh.condition).capitalize(), "cond": oh.condition, "src": c.id, "rounds": int(oh.get("duration_rounds", 10)), "tick_cid": c.id if tick_cid == "" else tick_cid, "tick_on": "start"}
		if oh.get("save_ends", false) and oh.has("save"):
			e.save_ends = {"ability": oh.save, "dc": int(oh.get("dc", 10))}
		if oh.condition == "grappled":
			# Escaping takes the grappled creature's action (see "Escape Grapple"), not a free save.
			e.rounds = 99
			e.escape_dc = int(oh.get("escape_dc", 10))
			e.erase("save_ends")
		elif oh.has("escape_dc"):
			# Other escapable holds (Giant Spider's web): a Strength check as an action ends it.
			e.rounds = 99
			e.escape_dc = int(oh.escape_dc)
			e.escape_with = oh.get("escape_with", ["str"])
			e.erase("save_ends")
		if oh.condition == "prone":
			e.rounds = 99
			e.tick_cid = t.id
		add_effect(t, e)
		# Drow Poison (armory chat 17): failing by 5 or more, the creature also falls unconscious while poisoned.
		if oh.has("sleep_by") and alive(t) and (int(oh.sleep_by) == 0 or int(t.get("last_save_margin", -99)) <= -int(oh.sleep_by)):
			add_effect(t, {"name": "Drugged sleep", "cond": "unconscious", "src": c.id, "rounds": int(e.rounds), "tick_cid": e.tick_cid, "tick_on": "start", "end_on_damage": true})
			log_line("  %s slumps unconscious." % nm(t))

func _multiattack(c: Dictionary, m: Dictionary, target: Dictionary) -> void:
	log_line("%s uses [b]%s[/b]." % [nm(c), m.name])
	var t = target
	for name in m.get("sequence", []):
		var atk = {}
		for a in attacks_of(c):
			if a.name == name:
				atk = a
				break
		if atk.is_empty():
			# Sequence might name a save action (e.g. Frightful Presence).
			for x in c.mactions:
				if x.name == name and x.get("kind", "") == "save":
					_monster_save_action(c, {"m": x, "area": x.get("area", {})}, [t], t.pos)
			continue
		if not alive(t) or t.hp <= 0:
			t = _nearest_enemy_in_range(c, atk)
			if t.is_empty():
				return
		var rng: int = int(atk.reach) if atk.melee else int(atk.get("long_range", atk.get("range", 0)))
		if dist(c, t) > rng:
			continue
		_attack_with(c, t, atk)

func _nearest_enemy_in_range(c: Dictionary, atk: Dictionary) -> Dictionary:
	var rng: int = int(atk.reach) if atk.melee else int(atk.get("long_range", atk.get("range", 0)))
	var best = {}
	var bd = 99999
	for o in enemies_of(c):
		if o.hp <= 0 and o.kind == "pc":
			continue
		var d = dist(c, o)
		if d <= rng and d < bd:
			bd = d
			best = o
	return best

func _monster_save_action(c: Dictionary, a: Dictionary, targets: Array, cellp: Vector2i) -> void:
	var m: Dictionary = a.m
	if int(m.get("recharge", 0)) > 0:
		c.recharge[m.name] = false
	log_line("%s uses [b]%s[/b]!" % [nm(c), m.name])
	var area: Dictionary = m.get("area", {})
	var victims: Array = targets
	if not area.is_empty():
		var shape: String = area.get("shape", "")
		var from_self: bool = shape in ["cone", "line", "emanation"] or (shape == "cube" and a.get("target", "") == "self_area")
		var cells = area_cells(c, area, cellp, from_self)
		fx("area", c.pos, cellp, _dmg_color(m.get("damage", [])), cells, _dmg_sfx(m.get("damage", [])))
		victims = creatures_in_cells(cells, c.id)
	var dc = int(m.get("dc", 10))
	# One damage roll for everyone caught (a dragon's breath is rolled once).
	var rolls: Array = []
	for d in m.get("damage", []):
		rolls.append(Dice.roll(d.dice).total)
	for t in victims:
		if not alive(t):
			continue
		var ok = saving_throw(t, m.get("save", "dex"), dc, c, {"cond": m.get("condition", ""), "magic": true, "dmg_type": _first_dmg_type(m.get("damage", []))})
		var parts: Array = []
		var di = 0
		for d in m.get("damage", []):
			var amt: int = int(rolls[di])
			di += 1
			if ok:
				amt = amt / 2 if m.get("half_on_save", true) else 0
			parts.append({"amount": amt, "type": d.type})
		if ok and t.features.has("evasion") and m.get("save", "") == "dex":
			parts = []
		elif not ok and t.features.has("evasion") and m.get("save", "") == "dex":
			for p in parts:
				p.amount = p.amount / 2
		if not parts.is_empty():
			apply_damage(t, parts, c, {"magic": true})
		if not ok and m.get("condition", "") != "" and alive(t):
			var e = {"name": str(m.condition).capitalize(), "cond": m.condition, "src": c.id, "rounds": int(m.get("duration_rounds", 10)), "tick_cid": c.id, "tick_on": "start"}
			if m.get("save_ends", false):
				e.save_ends = {"ability": m.get("save", "wis"), "dc": dc}
			add_effect(t, e)

## The first damage type in a list of damage entries ({type: ...}), "" if none: lets a save know it is
## against poison (Stout Resilience, Dwarven Resilience).
func _first_dmg_type(parts) -> String:
	if parts is Array and not parts.is_empty() and parts[0] is Dictionary:
		return str(parts[0].get("type", ""))
	return ""

func _dmg_color(parts: Array) -> String:
	var typ: String = parts[0].type if parts.size() > 0 else "force"
	return {"fire": "#ff7a2a", "cold": "#9fe6ff", "lightning": "#fff07a", "acid": "#9aff5a", "poison": "#6ad04a",
		"necrotic": "#8a4ac0", "radiant": "#fff2a8", "thunder": "#7aa8ff", "psychic": "#ff7ae0", "force": "#c8a0ff"}.get(typ, "#dddddd")

const MAGIC_TYPES := ["fire", "cold", "lightning", "thunder", "acid", "poison", "necrotic", "radiant", "psychic", "force"]

## Sound for spell or breath damage; physical damage (e.g. Magic Stone) gets a thrown-object sound.
func _dmg_sfx(parts: Array) -> String:
	if parts.is_empty():
		return "buff"
	var typ: String = parts[0].get("type", "force")
	if typ in ["bludgeoning", "piercing", "slashing"]:
		return "throw"
	return typ if typ in MAGIC_TYPES else "force"

## Sound for a weapon or natural attack: picked from the attack's name, then its damage type.
func _attack_sfx(atk: Dictionary, melee: bool) -> String:
	var parts: Array = atk.get("damage", [])
	var typ: String = parts[0].get("type", "") if parts.size() > 0 else ""
	if typ in MAGIC_TYPES and (atk.get("spell_attack", false) or atk.get("monster", false) and not melee):
		return _dmg_sfx(parts)
	var n = (str(atk.get("name", "")) + " " + str(atk.get("id", ""))).to_lower()
	if melee:
		if "bite" in n or "beak" in n: return "bite"
		if "claw" in n or "talon" in n or "rake" in n: return "claw"
		if atk.get("unarmed", false) or "unarmed" in n or "fist" in n or "slam" in n: return "punch"
		if typ == "bludgeoning": return "blunt"
		return "sword"
	if "crossbow" in n: return "crossbow"
	if "bow" in n or "arrow" in n: return "bow"
	return "throw"

# ================================================================ spells

func _make_effect(src: Dictionary, sp: Dictionary, e: Dictionary, dc: int, save_ab: String) -> Dictionary:
	var rounds = int(e.get("duration_rounds", sp.get("duration_rounds", 10)))
	if rounds <= 0:
		rounds = 9999
	var out = {"name": e.get("name", sp.get("name", "Effect")), "cond": e.get("condition", ""), "mods": e.get("mods", {}).duplicate(true),
		"src": src.get("id", ""), "spell": sp.get("id", ""), "rounds": rounds, "tick_cid": src.get("id", ""), "tick_on": "start",
		"conc": sp.get("concentration", false)}
	# An effect shorter than its spell (Heat Metal's 1-round disadvantage, Hunger of Hadar's blindness)
	# runs out without ending the caster's concentration.
	if out.conc and int(e.get("duration_rounds", 0)) > 0 and int(e.duration_rounds) < int(sp.get("duration_rounds", 0)):
		out.outlived = true
	if e.get("save_ends", false) and save_ab != "":
		out.save_ends = {"ability": save_ab, "dc": dc}
	# Levitate: the target rises (up to 20 ft) and hangs there (see EngineBase.add_effect, settle_fliers).
	if int(e.get("rise", 0)) > 0:
		out.rise = int(e.rise)
		out.levitate = true
	# Knocked prone lasts until the creature stands up, not until a timer runs out.
	if out.cond == "prone":
		out.rounds = 9999
		out.tick_cid = "none"
		out.conc = false
	# One-shot riders: Guiding Bolt's advantage is spent by the next attack, Mind Sliver's
	# penalty by the next save.
	# one_hit: a weapon rider spent by the next hit (Zephyr Strike, Hail of Thorns); ranged_only: it rides
	# on ranged weapon attacks only; one_own_attack: spent by the bearer's next attack roll (Frostbite);
	# keep_conc: spending it doesn't end the caster's concentration; save_on_damage_adv: the new save
	# when hurt has advantage (Hideous Laughter).
	for flag in ["one_attack", "one_save", "melee_only", "one_hit", "ranged_only", "one_own_attack", "one_roll", "keep_conc", "save_on_damage_adv", "escape_save", "escape_auto", "spent_on_miss", "any_attack", "no_heal_on_hit", "until_healed"]:
		if e.get(flag, false):
			out[flag] = true
	# Restraints you can tear free of with an action (Web, Entangle...): ability check vs the spell DC
	# (or a fixed DC, like Maze's 20).
	if e.get("escape", null) is Array:
		out.escape_dc = int(e.get("escape_dc", dc))
		out.escape_with = e.escape.duplicate()
	# Three-save countdowns (Flesh to Stone, Contagion), damage back at melee attackers (Fire Shield),
	# a sealed-off space (Maze, Resilient Sphere): copied for the handlers.
	for key in ["save_count", "retaliate", "on_miss", "trail"]:
		if e.get(key, null) is Dictionary:
			out[key] = e[key].duplicate(true)
	if str(e.get("pocket", "")) != "":
		out.pocket = str(e.pocket)
	if int(e.get("within", 0)) > 0:
		out.within = int(e.within)
	# An effect that outlasts the spell that made it (Holy Weapon ends as its burst blinds).
	if e.get("no_conc", false):
		out.conc = false
	if sp.get("id", "") in END_ON_DAMAGE_SPELLS:
		out.end_on_damage = true
	if sp.get("id", "") in ["hunters_mark", "hex"]:
		out.tag = sp.id
	# Contagion and the illness it brings are a disease (Divine Health, Lay on Hands, Lesser Restoration).
	if sp.get("id", "") in DISEASE_SPELLS:
		out.disease = true
	if str(e.get("tag", "")) != "":
		out.tag = e.tag
	out.dc = dc
	# Damage over time (Phantasmal Killer, Melf's Acid Arrow), a weapon-hit rider (smites),
	# a breath the target can exhale (Dragon's Breath): copied for the handlers to read.
	for key in ["tick_damage", "on_hit", "breath"]:
		if e.get(key, null) is Dictionary:
			out[key] = e[key].duplicate(true)
	# Enemies Abound: the target repeats the save each time it takes damage.
	if e.get("save_on_damage", false) and save_ab != "":
		out.save_on_damage = {"ability": save_ab, "dc": dc}
	return out

func _cast(c: Dictionary, a: Dictionary, targets: Array, cellp: Vector2i, params: Dictionary) -> bool:
	var sp = Data.spell(a.spell)
	var cb = sp.get("combat", null)
	var cbd: Dictionary = cb if cb is Dictionary else {}
	var slot = int(params.get("slot", a.slots[0] if a.slots.size() > 0 else 0))
	if not slot in a.slots:
		slot = a.slots[0]
	var opts: Dictionary = params.get("opts", {})
	# Racial magic limited to some creatures (a yuan-ti's Animal Friendship works on snakes only).
	var only_word: String = str(caster_entry(c, str(a.get("class", ""))).get("target_name", {}).get(str(a.spell), ""))
	if only_word != "" and str(a.get("class", "")) == "race":
		targets = targets.filter(func(o): return only_word in (str(o.get("monster_id", "")) + " " + str(o.get("name", ""))).to_lower())
		if targets.is_empty():
			log_line("[color=#888]%s only works on a %s.[/color]" % [sp.name, only_word])
			return false
	var meta: String = str(c.get("toggles", {}).get("metamagic", ""))
	var cost: String = a.cost
	# Metamagic.
	var mm_cost = 0
	match meta:
		"quickened":
			if cost == "action" or a.get("quickened", false):
				cost = "bonus"
				mm_cost = 2
			else:
				meta = ""
		"twinned":
			mm_cost = maxi(1, slot)
		"empowered", "careful", "distant":
			mm_cost = 1
		"heightened":
			mm_cost = 3
	if meta != "" and res_left(c, "sorcery_points") < mm_cost:
		meta = ""
		cost = a.get("base_cost", a.cost)
	# A readied spell is released with the reaction: its action and slot were spent when it was readied.
	if a.get("readied", false):
		meta = ""
		cost = "free"
	# Validate the economy before spending anything.
	if not a.get("readied", false) and not can_pay(c, cost):
		log_line("[color=#888]%s has no %s left for %s.[/color]" % [c.name, cost, sp.name])
		return false
	# Releasing an Arcane Abeyance bead takes an action; it isn't casting a spell.
	var block := "" if a.has("bead") else spell_block_reason(c, cost, int(a.level))
	if block == "":
		block = restcast_block(c, sp, action_cast_seconds(a, sp))
	if block != "":
		log_line("[color=#888]%s can't cast %s: %s.[/color]" % [c.name, sp.name, block])
		return false
	var ritual: int = int(a.get("ritual", 0))
	if ritual == 2 and res_left(c, "awakened_ritual") <= 0:
		log_line("[color=#888]%s has already used the Awakened Spellbook's quick ritual today.[/color]" % c.name)
		return false
	# Materials the spell uses up (Find Familiar's 10 gp of charcoal, incense and herbs): paid from the purse.
	# A scroll needs none, and creatures without a purse (monsters) aren't asked.
	var gp: int = 0 if a.has("bead") else spell_gold_cost(c, a, sp)
	# Warrior of the Gods (Zealot 3rd): a spell that only brings the zealot back to life needs no material components.
	if gp > 0 and str(sp.get("id", "")) in REVIVE_SPELLS and not targets.is_empty() and targets.all(func(o): return o.get("features", {}).has("warrior_of_the_gods")):
		gp = 0
		log_line("  (Warrior of the Gods: the gods ask no price for %s's return.)" % str(targets[0].name))
	if gp > 0:
		if not Inventory.pay(c, gp * 100):
			log_line("[color=#888]%s needs %d gp of materials to cast %s.[/color]" % [c.name, gp, sp.name])
			return false
		log_line("%s uses up %d gp of materials." % [nm(c), gp])
	if not s.in_combat:
		c.last_spell = str(sp.get("id", ""))
		_rest_spend(c, action_cast_seconds(a, sp), sp.name + (" (ritual)" if ritual > 0 else ""), "spell")
	if meta != "":
		spend_res(c, "sorcery_points", mm_cost)
		log_line("%s uses %s Spell (%d SP)." % [nm(c), meta.capitalize(), mm_cost])
		c.toggles.metamagic = ""
		Inventory.TC.metamagic_used(self, c, targets, sp)   # a Tasha shard's rider
	# Armory chat 17: a TCoE spellbook's rider (Heart Weaver's Primer, Duplicitous Manuscript: disadvantage on the
	# first save, as Heightened Spell does).
	if Inventory.FN.cast_begin(self, c, sp, meta) == "heightened":
		meta = "heightened"
	# Max targets.
	var max_t: int = int(a.get("max_targets", 1)) + int(a.get("targets_per_slot", 0)) * maxi(0, slot - int(a.level))
	# Split Enchantment: a second, different creature.
	if a.get("split", false) and max_t == 1:
		max_t = 2
		if targets.size() >= 2 and str(targets[0].id) == str(targets[1].id):
			targets = [targets[0]]
		if targets.size() >= 2:
			log_line("%s splits the enchantment between two creatures (Split Enchantment)." % nm(c))
	if meta == "twinned":
		max_t += 1
	# Darts, rays and beams can each go to a different creature (or several to the same one).
	max_t = maxi(max_t, spell_shots(c, a, slot))
	if targets.size() > max_t:
		targets = targets.slice(0, max_t)
	# Pay.
	pay(c, cost)
	if a.get("embodiment", false) and cost == "bonus" and res_left(c, "embodiment_of_the_law") > 0:
		spend_res(c, "embodiment_of_the_law")
		c.toggles.embodiment = false
		log_line("%s speaks with the Embodiment of the Law." % nm(c))
	var slot_spent := false
	var free_note := ""
	if a.get("readied", false):
		pass   # the Ready action already spent the slot
	elif a.has("bead"):
		# Arcane Abeyance: the spell frozen in the bead is let go; the bead is gone.
		var bead: Dictionary = {}
		for be in c.effects:
			if str(be.get("eid", "")) == str(a.bead):
				bead = be
		if bead.is_empty():
			return false
		c.effects.erase(bead)
		log_line("%s crushes the grey bead and the spell frozen inside it is let loose (Arcane Abeyance)." % nm(c))
	elif str(a.get("fx_cast", "")) != "":
		# A potion's at-will spell (Potion of Animal Friendship): no slot while the effect lasts.
		if not c.effects.any(func(x): return str(x.get("eid", "")) == str(a.fx_cast)):
			return false
		slot = int(a.level)
		free_note = "at will"
	elif str(a.get("item_uid", "")) != "":
		# A wand's charges or a scroll (Inventory). A failed check to read a scroll spends the action.
		if not Inventory.spend_for_cast(self, c, a, slot):
			return true
	elif a.get("psi", false):
		# Psionic Sorcery: sorcery points equal to the spell's level, no slot.
		slot = int(a.level)
		if not spend_res(c, "sorcery_points", int(a.level)):
			return false
		free_note = "Psionic Sorcery"
	elif int(a.get("ki_cost", 0)) > 0:
		# Shadow Arts, Searing Arc Strike: ki instead of a slot (1 more per level above the spell's own).
		var kn: int = int(a.ki_cost) + maxi(0, slot - int(a.level))
		if not spend_res(c, "ki", kn):
			return false
		free_note = "%d ki" % kn
	elif int(a.get("free_at", 0)) > 0 and slot == int(a.free_at) and (str(a.get("free_res", "")) in ["", "item_wish", "candle"] or res_left(c, str(a.free_res)) > 0):
		# Spell Mastery / Signature Spells: no slot at the spell's lowest level.
		free_note = "Spell Mastery"
		if str(a.get("free_res", "")) == "item_wish":
			Inventory.spend_wish(self, c)
			free_note = "Luck Blade's Wish"
		elif str(a.get("free_res", "")) == "candle":
			free_note = "Candle of Invocation"
		elif str(a.get("free_res", "")) != "":
			spend_res(c, str(a.free_res))
			free_note = {"restorative_reagents": "Restorative Reagents", "consult_the_spirits": "Consult the Spirits", "limited_wish": "Limited Wish"}.get(str(a.free_res), "Signature Spell")
			if str(a.free_res) == "limited_wish":
				c.wish_wait = Dice.d(4)
				c.erase("wish_spell")
				log_line("  The wish is granted; Limited Wish needs %d long rest%s before it can be used again." % [int(c.wish_wait), "" if int(c.wish_wait) == 1 else "s"])
	elif ritual > 0:
		slot = int(a.level)   # no slot spent
		if ritual == 2:
			spend_res(c, "awakened_ritual")
	elif a.get("innate", false) and (slot == int(a.slots[0]) or slots_free(c, slot) <= 0):
		spend_res(c, "innate_" + a.spell)
	elif a.get("surge", false):
		pass   # cast by a Wild Magic Surge: no slot
	elif slot > 0:
		spend_slot(c, slot)
		slot_spent = true
		_expert_divination(c, sp, slot)
		# Thief of Five Fates: Bane with a warlock slot, once per long rest.
		if a.spell in caster_entry(c, str(a.get("class", ""))).get("thief", []):
			spend_res(c, "thief_of_five_fates")
	# (Releasing an Arcane Abeyance bead isn't casting: it doesn't count for the bonus-action spell rule.)
	if s.in_combat and not a.has("bead") and not a.get("readied", false):
		if cost == "bonus": c.turn.cast_bonus = true
		elif cost == "action" and int(a.level) > 0: c.turn.cast_leveled_action = true
		if int(a.level) == 0: c.turn.cantrip = true
		if cost == "action" and str(a.get("class", "")) == "bard": c.turn.bard_action = true
	remove_effects_where(c, func(e): return e.get("cond", "") == "invisible" and e.get("breaks", false))
	# Magical Ambush (Arcane Trickster 9th): cast from hiding, the spell's saves this turn are at disadvantage.
	if c.get("turn", {}) is Dictionary:
		c.turn.erase("ambush_cast")
	if c.get("hidden", false) and c.features.has("magical_ambush") and c.get("turn", {}) is Dictionary:
		c.turn.ambush_cast = true
		log_line("%s strikes from hiding (Magical Ambush): saves against this spell are at disadvantage." % nm(c))
	c.hidden = false
	var lvtxt = "" if slot == 0 else " (level %d)" % slot
	if ritual == 1:
		lvtxt = " as a ritual (10 minutes longer, no slot)"
	elif ritual == 2:
		lvtxt = " as a quick ritual (Awakened Spellbook: no slot, normal casting time)"
	elif free_note != "":
		lvtxt = " (level %d, no slot: %s)" % [slot, free_note]
	log_line("%s casts [b][color=#c8a0ff]%s[/color][/b]%s." % [nm(c), sp.name, lvtxt])
	sfx("cast", c.id)
	# Manifest Mind (Order of Scribes 6th): the spell is cast from the spectral mind's space.
	if _via_mind:
		spend_res(c, "mind_cast")
		log_line("  ...through the Manifest Mind (%d more today)." % res_left(c, "mind_cast"))
	# Arcane Abeyance (Chronurgy 10th), when armed: a spell cast with a slot of 4th level or lower is frozen in a
	# grey bead instead of taking effect. Whoever holds the bead can let it go with an action, within the hour.
	if slot_spent and slot <= 4 and c.features.has("arcane_abeyance") and bool(c.get("toggles", {}).get("abeyance", false)) and res_left(c, "arcane_abeyance") > 0:
		c.toggles.abeyance = false
		spend_res(c, "arcane_abeyance")
		c.effects.append({"eid": new_id("e"), "name": "Bead: %s (level %d)" % [sp.name, slot], "tag": "abeyance_bead", "src": c.id, "bead_spell": str(sp.id), "bead_slot": slot,
			"dc": int(a.dc), "attack": int(a.spell_attack), "rounds": 600, "tick_cid": c.id, "tick_on": "start", "mods": {}})
		log_line("  [color=#c8a0ff]Time closes around the spell: it hangs frozen in a grey bead in %s's hand (Arcane Abeyance). The bead lasts 1 hour; its holder can release it with an action.[/color]" % nm(c))
		return true
	# Find Familiar: the familiar carries the touch to the target, using its reaction.
	var courier: Dictionary = C(_courier_id) if _courier_id != "" else {}
	if not courier.is_empty():
		use_reaction(courier)
		log_line("  %s delivers the touch (reaction)." % nm(courier))
	# Counterspell from the other side.
	if int(sp.level) > 0 and not a.get("psi", false) and _try_counterspell(c, sp, slot):
		return true
	# Spell Thief (Arcane Trickster 17th): a trickster the spell is aimed at may snatch it away.
	if not targets.is_empty():
		var before_n: int = targets.size()
		targets = _spell_thief(c, sp, targets)
		if targets.is_empty() and before_n > 0:
			return true
	# A Rod of Absorption, a Ring of Spell Turning or a Ring of Mind Shielding (armory chat 9).
	var before_w: int = targets.size()
	targets = RR.ward(self, c, sp, cbd, slot, targets)
	if not targets.is_empty():
		targets = WS.ward(self, c, sp, cbd, slot, targets)   # Staff of the Magi, Staff of Charming
	if not targets.is_empty():
		targets = WW.ward(self, c, sp, cbd, slot, targets)   # Amulet of Proof against Detection, Ioun Stone of Absorption
	if targets.is_empty() and before_w > 0:
		if sp.get("concentration", false):
			end_concentration(c, true)
		return true
	if sp.get("concentration", false):
		start_concentration(c, sp.id, sp.name)
	# Sanctuary: a harmful spell aimed at a warded creature needs a WIS save first; on a failure the
	# caster picks a new target in range, or that part of the spell is lost. Casting a harmful spell at
	# an enemy ends the caster's own ward. (Spell attacks are checked per attack roll in roll_attack.)
	var harmful: bool = cbd.get("save", null) != null or cbd.has("damage") or int(cbd.get("darts", 0)) > 0
	if harmful and cbd.get("attack", null) == null and cbd.get("target", "") in ["enemy", "creature"]:
		var kept: Array = []
		var taken: Array = targets.map(func(o): return o.id)
		# Magic Missile's darts keep repeat picks (two darts at one creature); the Sanctuary check is
		# made once per creature, not once per dart.
		var repeats: bool = spell_shots(c, a, slot) > 0
		var redirected: Dictionary = {}
		for t in targets:
			var nt: Dictionary = redirected[t.id] if redirected.has(t.id) else sanctuary_target(c, t, maxi(5, int(sp.get("range", 0))), taken)
			redirected[t.id] = nt
			if nt.is_empty():
				continue
			_break_sanctuary(c, nt)
			if repeats or not nt in kept:
				kept.append(nt)
			if not nt.id in taken:
				taken.append(nt.id)
		if kept.is_empty() and not targets.is_empty():
			log_line("  The spell is lost.")
			if sp.get("concentration", false):
				end_concentration(c, true)
			return true
		targets = kept
	# Emissary of Redemption: casting a spell on a creature ends the paladin's protection against it.
	# Compelled Duel: a spell aimed at a hostile creature other than the one held in the duel ends it.
	for t in targets:
		if t is Dictionary and t.get("id", "") != c.id:
			redemption_broken(c, t)
			if sp.id != "compelled_duel":
				duel_turns_on(c, t, "cast a spell at")
				# An ally of the duellist casting a harmful spell at the creature held in the duel ends it too
				# (PHB p.224), damage or not.
				if hostile(c, t):
					for p in all_combatants():
						if p.id != c.id and not hostile(p, c) and duel_target(p).get("id", "") == t.id:
							end_duel(p, "%s cast a harmful spell at %s" % [str(c.name), str(t.name)])
	# Which class cast it (Elder Champion: disadvantage on saves against the paladin's own spells).
	c.casting_class = str(a.get("class", ""))
	if cbd.is_empty():
		log_line("  [color=#999](%s has no combat automation — the DM resolves its effects.)[/color]" % sp.name)
		_surge_check(c, a, sp)
		return true
	var ctx = {"slot": slot, "upl": maxi(0, slot - int(sp.level)), "meta": meta, "opts": opts, "entry": caster_entry(c, a["class"]),
		"dc": int(a.dc), "attack": int(a.spell_attack), "cell": cellp,
		# Magical Inspiration: a Bardic Inspiration die may go on one target's damage or healing; an area roll is shared, so not then.
		"mi_ok": cbd.get("area", {}).is_empty() and targets.size() <= 1}
	# Wild Magic Surge: the next damaging spell deals maximum damage.
	if has_tag(c, "surge_maximize") and (cbd.has("damage") or int(cbd.get("darts", 0)) > 0):
		ctx.surge_max = true
		remove_effects_where(c, func(e): return e.get("tag", "") == "surge_maximize")
	# Find Steed: "while mounted on your steed, you can make any spell you cast that targets only you also
	# target your steed."
	var bonded: Dictionary = mount_of(c) if c.has("mount") else {}
	var share_from: String = "Find Steed"
	# Share Spells (Beast Master 15th): the same for the ranger's companion within 30 ft.
	if (bonded.is_empty() or not bonded.get("steed", false)) and c.features.has("share_spells"):
		var bc := beast_companion_of(c)
		if not bc.is_empty() and int(bc.hp) > 0 and dist(c, bc) <= 30:
			bonded = bc
			share_from = "Share Spells"
	if not bonded.is_empty() and (bonded.get("steed", false) or share_from == "Share Spells") and str(bonded.get("summoner", "")) == str(c.id) and not cbd.has("summon"):
		var ctgt: String = str(cbd.get("target", "self"))
		var self_only: bool = ctgt == "self" and cbd.get("area", {}).is_empty() and cbd.get("aura", {}).is_empty() and not has_method("_sp_" + str(cbd.get("special", "-")))
		var picked_self: bool = ctgt in ["ally", "creature"] and targets.size() == 1 and str(targets[0].id) == str(c.id)
		if self_only or picked_self:
			ctx.share = [bonded]
			if picked_self:
				targets = targets + [bonded]
			log_line("  The spell covers %s too (%s)." % [nm(bonded), share_from])
	var special: String = cbd.get("special", "")
	if special != "" and has_method("_sp_" + special):
		var handled: bool = call("_sp_" + special, c, sp, cbd, targets, ctx)
		if handled:
			_after_cast(c, sp, ctx)
			_voice_of_authority(c, slot, targets, opts)
			_surge_check(c, a, sp)
			return true
	_generic_spell(c, sp, cbd, targets, ctx)
	_after_cast(c, sp, ctx)
	_voice_of_authority(c, slot, targets, opts)
	_surge_check(c, a, sp)
	return true

## Voice of Authority (Order Domain): after a spell of 1st level or higher that targets an ally, that ally (the
## first one, if several) can use its reaction to make one weapon attack against a creature the cleric can see:
## opts.voice_target if given, else the nearest foe in the ally's reach.
func _voice_of_authority(c: Dictionary, slot: int, targets: Array, opts: Dictionary) -> void:
	if not c.features.has("voice_of_authority") or slot < 1:
		return
	for ally in targets:
		if ally.id == c.id or hostile(c, ally) or not alive(ally) or ally.hp <= 0 or not can_react(ally) or is_incapacitated(ally):
			continue
		var pick: Dictionary = {}
		var atk: Dictionary = {}
		var want: Dictionary = C(str(opts.get("voice_target", "")))
		var foes: Array = [want] if not want.is_empty() else enemies_of(c)
		foes = foes.filter(func(o): return alive(o) and o.hp > 0 and hostile(c, o) and can_see(c, o))
		foes.sort_custom(func(x, y): return dist(ally, x) < dist(ally, y))
		for o in foes:
			for w in attacks_of(ally):
				if w.get("spell_attack", false) or w.get("cost", "attack") != "attack":
					continue
				var reach: int = int(w.get("reach", 5)) if w.get("melee", true) else int(w.get("range", 0))
				if dist(ally, o) <= reach and los(ally, o):
					atk = w
					break
			if not atk.is_empty():
				pick = o
				break
		if pick.is_empty():
			return
		use_reaction(ally)
		log_line("%s's Voice of Authority spurs %s to strike at %s!" % [nm(c), nm(ally), nm(pick)])
		_attack_with(ally, pick, atk, {"opportunity": true})
		return

func _after_cast(c: Dictionary, sp: Dictionary, ctx: Dictionary) -> void:
	Inventory.FN.after_cast(self, c, sp)   # Protective Verses, Planecaller's Codex (armory chat 17)
	var cb = sp.get("combat", null)
	if cb is Dictionary and cb.get("repeat", null) is Dictionary:
		_start_repeat(c, sp, cb, ctx)
	_after_cast_wards(c, sp, ctx)
	# Grasping Tentacles (Fathomless 10th): casting Evard's Black Tentacles gives temporary hit points equal to the
	# warlock level.
	if str(sp.get("id", "")) == "evards_black_tentacles" and c.features.has("grasping_tentacles"):
		grant_temp_hp(c, int(c.class_levels.get("warlock", 10)), "Grasping Tentacles")
	if cb is Dictionary and cb.get("save", null) != null:
		remove_effects_where(c, func(e): return e.get("tag", "") == "surge_save_dis")
	# Heart of the Storm (Storm Sorcery 6th): a 1st+ level spell dealing lightning or thunder damage makes the storm
	# lash out: enemies within 10 ft take half the sorcerer level in lightning or thunder damage.
	if c.features.has("heart_of_the_storm") and int(sp.get("level", 0)) >= 1 and cb is Dictionary:
		var typ := ""
		for d in cb.get("damage", []):
			if str(d.get("type", "")) in ["lightning", "thunder"]:
				typ = str(d.type)
				break
		if typ != "":
			var amt: int = maxi(1, int(c.class_levels.get("sorcerer", 6)) / 2)
			for o in enemies_of(c):
				if alive(o) and o.hp > 0 and dist(o, c) <= 10:
					apply_damage(o, [{"amount": amt, "type": typ}], c, {"magic": true})

# ---------------------------------------------------------------- repeatable spells
# combat.repeat: what the caster can do again on later turns while the spell lasts (Call Lightning's
# bolt, Flame Blade's slashes, Bigby's Hand, Draconic Transformation's breath, Melf's meteors...).
#   cost: action | bonus | attack (uses the Attack action, so Extra Attack applies) | free
#   combat: a combat block resolved like a spell (target, area, save, damage, attack, special...)
#     weapon_attack: true makes it a weapon attack (Shadow Blade) using the caster's STR or DEX
#     move_zone: true moves the spell's zone to the chosen point (Flaming Sphere, Dawn); "move": max feet,
#       "ram": creatures in the new spot are caught at once
#   uses / uses_per_slot: limited shots (Melf's Minute Meteors, Crown of Stars); per_use: shots per action
#   same_turn: usable on the turn it's cast (otherwise from the next turn)
#   range, label, origin: "cell" (the area starts from the point picked at casting: Illusory Dragon)
#   ends_spell: using it ends the spell (Holy Weapon's burst, Delayed Blast Fireball's detonation)
#   stack: casting it again adds a second batch instead of replacing the first (Goodberry: each batch of ten
#     berries keeps its own count and its own 24 hours)
# While it lasts the caster carries a "repeat" marker effect; concentration spells lose it with
# concentration, the others when their duration runs out.

func _start_repeat(c: Dictionary, sp: Dictionary, cbd: Dictionary, ctx: Dictionary) -> void:
	var rp: Dictionary = cbd.repeat
	if sp.get("concentration", false) and c.conc.get("spell", "") != sp.id:
		return
	var uses: int = int(rp.get("uses", 0))
	if uses > 0:
		uses += int(rp.get("uses_per_slot", 0)) * int(ctx.upl)
	var ename := "%s (active)" % sp.name
	if not rp.get("stack", false):
		remove_effects_where(c, func(e): return e.get("tag", "") == "repeat" and e.get("spell", "") == sp.id)
	else:
		# Each batch needs a name of its own (add_effect refreshes a same-named effect instead of adding one).
		var nb := 1
		while c.effects.any(func(e): return str(e.get("name", "")) == "%s (batch %d)" % [sp.name, nb]):
			nb += 1
		ename = "%s (batch %d)" % [sp.name, nb]
	add_effect(c, {"name": ename, "tag": "repeat", "spell": sp.id, "src": c.id, "uses": uses,
		"upl": int(ctx.upl), "slot": int(ctx.slot), "dc": int(ctx.dc), "attack": int(ctx.attack), "class": str(ctx.entry.get("class", "")),
		"conc": sp.get("concentration", false), "rounds": maxi(1, int(rp.get("rounds", sp.get("duration_rounds", 10)))), "tick_cid": c.id, "tick_on": "start",
		"cast_serial": int(c.get("turn", {}).get("serial", -1)), "origin": ctx.cell})

## The actions offered by `c`'s active repeatable spells.
func _repeat_actions(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.effects:
		if e.get("tag", "") != "repeat":
			continue
		var sp = Data.spell(str(e.get("spell", "")))
		var rp = sp.get("combat", {}).get("repeat", null) if sp.get("combat", null) is Dictionary else null
		if not rp is Dictionary:
			continue
		var sub: Dictionary = rp.get("combat", {})
		var tgt: String = str(sub.get("target", "enemy"))
		var rng: int = int(rp.get("range", sp.get("range", 0)))
		if rng <= 0:
			rng = 5 if sub.get("attack", null) == "melee" or sub.get("weapon_attack", false) else 60
		var desc: String = str(rp.get("desc", "Use %s again." % sp.name))
		if int(e.get("uses", 0)) > 0:
			desc += " (%d left)" % int(e.uses)
		if rp.get("stack", false) and int(e.get("rounds", 0)) > 600:
			desc += " Spoils in about %d hours." % (int(e.rounds) / 600)
		var a = _act("rp:" + str(e.eid), str(rp.get("label", sp.name)), "feature", str(rp.get("cost", "action")), tgt, rng, desc,
			{"cat": "spell", "eid": e.eid, "area": sub.get("area", {}), "max_targets": int(sub.get("max_targets", 1)), "repeat": true, "spell": sp.id,
			# Moving a zone: the UI previews and snaps it like the spell's own area (a corner for spheres).
			"zone_area": sp.get("combat", {}).get("area", {}) if sub.get("move_zone", false) else {}})
		if tgt == "self" and sub.get("area", {}).is_empty():
			a.target = "self"
		if s.in_combat and not rp.get("same_turn", false) and int(e.get("cast_serial", -1)) == int(c.get("turn", {}).get("serial", -2)):
			a.enabled = false
			a.reason = "Starts on your next turn"
		out.append(a)
	return out

func _repeat_effect(c: Dictionary, eid: String) -> Dictionary:
	for e in c.effects:
		if e.get("eid", "") == eid and e.get("tag", "") == "repeat":
			return e
	return {}

func _run_repeat(c: Dictionary, eid: String, targets: Array, cellp: Vector2i, opts: Dictionary) -> void:
	var e: Dictionary = _repeat_effect(c, eid)
	if e.is_empty():
		return
	var sp = Data.spell(str(e.spell))
	var rp: Dictionary = sp.combat.repeat
	var sub: Dictionary = rp.get("combat", {})
	var ctx = {"slot": int(e.slot), "upl": int(e.upl), "meta": "", "opts": opts, "entry": caster_entry(c, str(e.get("class", ""))),
		"dc": int(e.dc), "attack": int(e.attack), "cell": cellp}
	if str(rp.get("origin", "")) == "cell" and e.get("origin", null) is Vector2i:
		ctx.origin_cell = e.origin
	log_line("%s uses [b]%s[/b]." % [nm(c), str(rp.get("label", sp.name))])
	var shots: int = maxi(1, int(rp.get("per_use", 1)))
	if int(e.get("uses", 0)) > 0:
		shots = mini(shots, int(e.uses))
	for i in shots:
		if sub.get("move_zone", false):
			_move_spell_zone(c, sp, rp, cellp)
		elif sub.get("weapon_attack", false):
			if not targets.is_empty():
				_attack_with(c, targets[0], _conjured_weapon(c, sp, sub, int(e.upl)), {})
		elif str(sub.get("special", "")) != "" and has_method("_sp_" + str(sub.special)):
			call("_sp_" + str(sub.special), c, sp, sub, targets, ctx)
		else:
			_generic_spell(c, sp, sub, targets, ctx)
	# Goodberry: a berry is a day's nourishment (food and water tracked: GameCalendar.FOOD).
	if str(sp.id) == "goodberry":
		for t in targets:
			var tc: Dictionary = t if t is Dictionary else C(str(t))
			if not tc.is_empty():
				GameCalendar.FOOD.berry(self, tc)
	if int(e.get("uses", 0)) > 0:
		e.uses = int(e.uses) - shots
		if int(e.uses) <= 0:
			c.effects.erase(e)
			log_line("  That was the last of %s." % sp.name)
			if sp.get("concentration", false) and c.conc.get("spell", "") == sp.id:
				end_concentration(c, true)
	if rp.get("ends_spell", false):
		c.effects.erase(e)
		if c.conc.get("spell", "") == sp.id:
			end_concentration(c, true)

## A conjured blade used as a weapon (Shadow Blade): finesse, so STR or DEX, with proficiency.
func _conjured_weapon(c: Dictionary, sp: Dictionary, sub: Dictionary, upl: int) -> Dictionary:
	var ab: int = maxi(ability_mod(c, "str"), ability_mod(c, "dex"))
	var dice: String = str(sub.get("damage", [{"dice": "2d8"}])[0].dice)
	var steps: int = upl
	if sp.id == "shadow_blade":
		steps = mini(3, (upl + 1) / 2)  # 3d8 at 3rd-4th, 4d8 at 5th-6th, 5d8 at 7th+
	if steps > 0 and str(sub.get("upcast_dice", "")) != "":
		dice = Dice.add(dice, Dice.times(str(sub.upcast_dice), steps))
	dice = Dice.add(dice, str(ab))
	return {"id": "conj_" + sp.id, "name": sp.name, "melee": true, "to_hit": int(c.get("prof", 2)) + ab, "reach": 5,
		"damage": [{"dice": dice, "type": str(sub.get("damage", [{"type": "psychic"}])[0].type)}], "magic": true, "props": ["finesse", "light"], "die": "1d8"}

## Move a spell's zone so it's centred on `cell` (Flaming Sphere, Dust Devil, Dawn, Healing Spirit...).
func _move_spell_zone(c: Dictionary, sp: Dictionary, rp: Dictionary, dest: Vector2i) -> void:
	for z in s.zones:
		if z.get("src", "") != c.id or z.get("spell", "") != sp.id:
			continue
		var from: Vector2i = z.get("center", dest)
		if int(rp.get("move", 0)) > 0 and cheb(from, dest) * 5 > int(rp.move):
			log_line("  That's too far to move it (%d ft max)." % int(rp.move))
			return
		z.center = dest
		z.cells = area_cells(c, z.get("area", {"shape": "sphere", "size": 5}), dest, false)
	log_line("  %s moves." % sp.name)
	if rp.get("ram", false):
		for z in s.zones.duplicate():
			if z.get("src", "") != c.id or z.get("spell", "") != sp.id or z.get("hidden", false):
				continue
			for o in creatures_in_cells(z.cells, c.id):
				if _zone_applies(z, o) and _zone_once(z, o):
					_resolve_area_effect(c, o, z.data, int(z.dc), z.spell, int(z.get("upl", 0)), z)
			break

func _after_cast_wards(c: Dictionary, sp: Dictionary, ctx: Dictionary) -> void:
	if c.features.has("arcane_ward") and sp.get("school", "") == "abjuration" and int(ctx.slot) > 0:
		var mx: int = 2 * c.class_levels.get("wizard", 2) + int(c.mods.int)
		if not c.get("ward_made", false):
			c.ward = mx
			c.ward_made = true
		else:
			c.ward = mini(mx, int(c.ward) + 2 * int(ctx.slot))
		log_line("  Arcane Ward: %d HP." % c.ward)

## Expert Divination (Divination 6th): casting a divination spell of 2nd level or higher with a slot gives back
## one spent slot of a lower level, 5th at most (the highest one that is spent).
func _expert_divination(c: Dictionary, sp: Dictionary, slot: int) -> void:
	if not c.features.has("expert_divination") or slot < 2 or str(sp.get("school", "")) != "divination":
		return
	for L in range(mini(5, slot - 1), 0, -1):
		if L <= c.slots_used.size() and int(c.slots_used[L - 1]) > 0:
			c.slots_used[L - 1] = int(c.slots_used[L - 1]) - 1
			log_line("  Expert Divination: %s regains a level %d spell slot." % [nm(c), L])
			return

## Gravity Well (Graviturgy 6th): a spell aimed at a creature that hits it, or whose save it fails, moves it 5 ft:
## away from the wizard, toward it, or not at all (the wizard's Gravity Well setting). Once per creature per
## casting; area spells don't count.
func _gravity_well(c: Dictionary, t: Dictionary, cbd: Dictionary, ctx: Dictionary) -> void:
	if not c.features.has("gravity_well") or not alive(t) or t.id == c.id or not hostile(c, t):
		return
	if not str(cbd.get("target", "")) in ["enemy", "creature"] or not cbd.get("area", {}).is_empty():
		return
	var mode := str(c.get("toggles", {}).get("gravity_well", ""))
	if mode == "off":
		return
	if not ctx.get("gw", null) is Dictionary:
		ctx.gw = {}
	if ctx.gw.has(t.id):
		return
	ctx.gw[t.id] = true
	var was: Vector2i = t.pos
	if mode == "pull":
		pull_creature(t, center_of(c), 5)
	else:
		push_creature(t, center_of(c), 5)
	if t.pos != was:
		log_line("  Gravity shifts under %s: 5 ft %s (Gravity Well)." % [nm(t), "closer" if mode == "pull" else "away"])

## Counterspell (reaction, 60 ft, a creature the counterspeller can see). A player is asked without being told
## which spell it is or its level (PHB: that takes a check of its own) and picks the slot to spend; an automatic
## caster counters every leveled spell with the lowest slot that stops it outright.
## Spell Thief (Arcane Trickster 17th), once per long rest: when a creature casts a spell aimed at the trickster, its
## reaction makes the caster save with its spellcasting ability modifier against the trickster's spell DC. On a
## failure the spell has no effect on the trickster, and a spell of 1st level or higher that the trickster could cast
## is added to its spells until its next long rest (about the 8 hours the feature gives). Returns the targets left.
## Spells that catch the trickster only in an area aren't intercepted.
func _spell_thief(caster: Dictionary, sp: Dictionary, targets: Array) -> Array:
	var out: Array = targets.duplicate()
	var seen := {}
	for t in targets:
		if seen.has(t.id) or t.id == caster.id or not t.get("features", {}).has("spell_thief") or not hostile(t, caster):
			continue
		seen[t.id] = true
		if res_left(t, "spell_thief") <= 0 or not can_react(t) or is_incapacitated(t):
			continue
		if not fix_use(t, "spell_thief", true, "%s casts %s at %s. Spell Thief: try to steal it?" % [caster.name, sp.name, t.name]):
			continue
		spend_res(t, "spell_thief")
		use_reaction(t)
		var ab := "int"
		var bm := -99
		for k in ["int", "wis", "cha"]:
			if ability_mod(caster, k) > bm:
				bm = ability_mod(caster, k)
				ab = k
		for e in caster.get("casting", []):
			if sp.id in e.get("spells", []) or sp.id in e.get("at_will", []):
				ab = str(e.get("ability", ab))
				bm = ability_mod(caster, ab)
				break
		var dc: int = best_spell_dc(t)
		var r: Dictionary = Dice.roll_d20(0, caster.get("tags", {}).has("halfling_lucky"))
		var tot: int = int(r.roll) + bm
		dice_event(caster.id, "%s save (Spell Thief) · DC %d" % [ab.to_upper(), dc], d20_faces(r), bm, tot, "SUCCESS" if tot >= dc else "FAIL", t.id)
		if tot >= dc:
			log_line("  %s reaches for the spell, but %s holds on (%s %d vs DC %d)." % [nm(t), nm(caster), ab.to_upper(), tot, dc])
			continue
		out = out.filter(func(o): return o.id != t.id)
		log_line("  [color=#c8a0ff]%s steals the magic of %s (%s %d vs DC %d): it has no effect on them.[/color]" % [nm(t), sp.name, ab.to_upper(), tot, dc])
		var lv: int = int(sp.get("level", 0))
		for e in t.get("casting", []):
			if str(e.get("class", "")) == "rogue":
				if lv >= 1 and lv <= int(e.get("max_level", 0)) and not sp.id in e.get("spells", []):
					e.spells.append(sp.id)
					t.stolen_spells = t.get("stolen_spells", []) + [sp.id]
					log_line("  %s can cast %s until their next long rest." % [nm(t), sp.name])
				break
	return out

func _try_counterspell(caster: Dictionary, sp: Dictionary, slot: int) -> bool:
	for o in enemies_of(caster):
		if not fix_ready(o, "counterspell") or dist(o, caster) > 60 or not can_see(o, caster):
			continue
		var auto_lv: int = lowest_slot(o, maxi(3, mini(slot, 9)))
		if auto_lv == 0:
			auto_lv = lowest_slot(o, 3)
		# A Signature Spell (wizard 20th): Counterspell at 3rd level without a slot, once per short rest.
		var free3: bool = free_cast_level(o, "counterspell") == 3
		if free3 and (slot <= 3 or auto_lv == 0):
			auto_lv = 3
		var choices: Array = []
		for l in range(3, 10):
			if l == 3 and free3:
				choices.append(["Level 3 (Signature Spell: no slot)", 3])
			elif slots_free(o, l) > 0 and knows_spell(o, "counterspell"):
				choices.append(["Level %d slot" % l, l])
		# A scroll of Counterspell: read at the scroll's level (3rd), answered with the value SCROLL_PICK.
		var csc: Dictionary = reaction_scroll(o, "counterspell")
		if not csc.is_empty():
			choices.append(["Read your scroll of Counterspell (level 3)", SCROLL_PICK])
			if auto_lv == 0 or not knows_spell(o, "counterspell"):
				auto_lv = SCROLL_PICK
		var lv: int = fix_pick(o, "counterspell", choices, auto_lv,
			"%s is casting a spell. Counterspell it? A slot of the spell's level or higher stops it; a lower one needs an ability check (DC 10 + the spell's level). You can't tell which spell it is." % caster.name)
		var by_scroll: bool = lv == SCROLL_PICK
		if by_scroll:
			lv = 3
		if lv <= 0 or pay_reaction_spell(o, "counterspell", 3, 0 if by_scroll else lv, by_scroll) <= 0:
			continue
		use_reaction(o)
		log_line("%s casts [b]Counterspell[/b] (level %d)!" % [nm(o), lv])
		fx("bolt", o.pos, caster.pos, "#7ad0ff", [], "force")
		if slot <= lv:
			log_line("  [color=#7ad0ff]%s's %s is countered![/color]" % [nm(caster), sp.name])
			return true
		var e: Dictionary = {}
		for ce in o.casting:
			if "counterspell" in ce.get("spells", []):
				e = ce
				break
		var cmod: int = int(o.get("mods", {}).get(Inventory._casting_ability(o), 0)) if e.is_empty() else int(e.get("mod", 0))
		var roll: int = int(Dice.roll_d20(0, o.tags.has("halfling_lucky")).roll) + cmod
		if roll >= 10 + slot:
			log_line("  Ability check %d vs DC %d — [color=#7ad0ff]countered![/color]" % [roll, 10 + slot])
			return true
		log_line("  Ability check %d vs DC %d — the spell gets through." % [roll, 10 + slot])
		return false
	return false

func _spell_mod(c: Dictionary, ctx: Dictionary) -> int:
	return int(ctx.entry.get("mod", 0))

## Build damage parts (unrolled) for a spell at a slot.
func _spell_damage(c: Dictionary, sp: Dictionary, cbd: Dictionary, ctx: Dictionary) -> Array:
	var parts: Array = []
	var tier = 1
	if cbd.get("cantrip_scaling", false) or int(sp.get("level", 0)) == 0 and cbd.has("damage"):
		var cl = int(c.get("cl", c.level))
		tier = 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	var first = true
	for d in cbd.get("damage", []):
		var dice: String = d.dice
		if int(sp.get("level", 0)) == 0 and cbd.get("cantrip_scaling", true) and not cbd.get("beams_scale", false) and not cbd.get("special", "") in ["magic_stone"]:
			dice = Dice.scale_dice(dice, tier)
		if first and int(ctx.upl) > 0 and cbd.get("upcast_dice", "") != "":
			var up_steps: int = ctx.upl
			if sp.id in ["spiritual_weapon", "flame_blade", "shadow_blade", "elemental_weapon"]:
				up_steps = ctx.upl / 2
			dice = Dice.add(dice, Dice.times(cbd.upcast_dice, up_steps))
		var typ: String = d.type
		var dt: String = str(ctx.opts.get("dtype", ""))
		if dt != "" and dt in Data.DAMAGE_TYPES and (sp.id == "chromatic_orb" or c.features.has("awakened_spellbook") or sp.id in ["dragons_breath", "elemental_weapon", "spirit_shroud"]):
			typ = dt
		# Enhanced Bond (Wildfire 6th): with the wildfire spirit out, a spell's fire damage roll gains 1d8.
		if first and typ == "fire" and c.features.has("enhanced_bond") and not _wildfire_spirit_of(c).is_empty():
			dice = Dice.add(dice, "1d8")
		if first:
			var flat = 0
			if cbd.get("add_mod", false): flat += _spell_mod(c, ctx)
			if sp.id == "eldritch_blast" and "agonizing_blast" in c.get("invocations", []): flat += int(c.mods.cha)
			if c.features.has("potent_spellcasting") and int(sp.level) == 0 and ctx.entry.get("class", "") == "cleric": flat += int(c.mods.wis)
			if c.features.has("empowered_evocation") and sp.get("school", "") == "evocation" and ctx.entry.get("class", "") == "wizard": flat += int(c.mods.int)
			if c.features.has("elemental_affinity") and typ == str(c.choices.get("dragon_ancestor", "fire")): flat += int(c.mods.cha)
			if c.features.has("alchemical_savant") and ctx.entry.get("class", "") == "artificer" and typ in ["acid", "fire", "necrotic", "poison"]: flat += maxi(1, int(c.mods.int))
			# Radiant Soul (Celestial 6th): + CHA to one fire or radiant damage roll of a warlock spell.
			if c.features.has("radiant_soul_warlock") and ctx.entry.get("class", "") == "warlock" and typ in ["fire", "radiant"]: flat += maxi(1, int(c.mods.cha))
			if flat != 0:
				dice = Dice.add(dice, str(flat))
			if c.features.has("arcane_firearm") and ctx.entry.get("class", "") == "artificer":
				dice = Dice.add(dice, "1d8")
		first = false
		parts.append({"dice": dice, "type": typ})
	# Armory chat 15: a Dark Shard Amulet adds 1d6 necrotic to a warlock cantrip, once between dawns.
	Inventory.XG.spell_rider(self, c, sp, str(ctx.entry.get("class", "")), parts)
	# Power Surge (War Magic 6th): once a turn, a damaging wizard spell spends a surge for half the wizard level in
	# force damage.
	if not parts.is_empty() and c.features.has("power_surge") and ctx.entry.get("class", "") == "wizard" and res_left(c, "power_surge") > 0 \
			and not c.get("turn", {}).get("once", {}).get("power_surge", false) and s.in_combat:
		spend_res(c, "power_surge")
		if c.get("turn", {}) is Dictionary and not c.turn.is_empty():
			if not c.turn.has("once"):
				c.turn.once = {}
			c.turn.once.power_surge = true
		parts.append({"dice": str(maxi(1, int(c.class_levels.get("wizard", 6)) / 2)), "type": "force"})
		log_line("  %s releases a Power Surge." % nm(c))
	# Overchannel: armed with the toggle, a 1st-5th level wizard spell deals maximum damage. The first use after a
	# long rest is free; each later one costs 2d12 necrotic damage per spell level.
	if not parts.is_empty() and c.get("toggles", {}).get("overchannel", false) and ctx.entry.get("class", "") == "wizard" \
			and int(sp.get("level", 0)) >= 1 and int(ctx.get("slot", sp.get("level", 1))) <= 5:
		c.toggles.overchannel = false
		ctx.overchannel = true
		log_line("  %s overchannels the spell!" % nm(c))
		if c.get("overchannel_used", false):
			apply_damage(c, [{"amount": Dice.roll("%dd12" % (2 * int(ctx.get("slot", sp.get("level", 1))))).total, "type": "necrotic"}], {}, {"ignore_resist": "necrotic"})
		c.overchannel_used = true
	return parts

## The dice tray's damage roll: the dice shown, with whatever else was added (modifiers, rage...) as the bonus.
func _damage_dice_event(c: Dictionary, t: Dictionary, faces: Array, parts: Array, crit: bool) -> void:
	var total := 0
	for p in parts:
		total += int(p.get("amount", 0))
	var sum := 0
	for f in faces:
		sum += int(f.v)
	dice_event(c.id, "Damage" + (" (crit)" if crit else ""), faces, total - sum, total, "", str(t.get("id", "")), "damage")

func _roll_parts(c: Dictionary, parts: Array, crit: bool, ctx: Dictionary) -> Array:
	var out: Array = []
	var faces: Array = []
	var adept: String = ""
	if c.get("feats", []).has("elemental_adept"):
		adept = str(c.choices.get("elemental_adept", "fire"))
	for p in parts:
		var o = {"crit": crit}
		if adept == p.type:
			o.min_die = 2
		# Destructive Wrath (Tempest Domain): maximum lightning or thunder damage for Channel Divinity.
		# (Not on the roll made only for objects caught in an area.)
		if p.type in ["lightning", "thunder"] and not ctx.get("objects_only", false) and destructive_wrath_ok(c, str(p.dice), crit):
			o.max = true
			log_line("  %s calls on Destructive Wrath!" % nm(c))
		# Overchannel (Evocation 14th): maximum damage from a wizard spell of 1st-5th level.
		if ctx.get("overchannel", false) and not ctx.get("objects_only", false):
			o.max = true
		if ctx.get("surge_max", false) and not ctx.get("objects_only", false):
			o.max = true
		var r = Dice.roll(p.dice, o)
		var amt: int = r.total
		faces.append_array(r.dice)
		# Spell Bombardment (Wild Magic 18th): once a turn, a spell damage die that rolls its highest adds one more.
		if c.get("features", {}).has("spell_bombardment") and ctx.has("entry") and not ctx.get("objects_only", false) and not o.get("max", false):
			var once_b: Dictionary = c.get("turn", {}).get("once", {}) if c.get("turn", {}) is Dictionary else {}
			if not once_b.get("bombard", false):
				for fd in r.dice:
					if int(fd.get("v", 0)) == int(fd.get("s", 0)) and int(fd.get("s", 0)) > 1:
						var extra_d: int = Dice.d(int(fd.s))
						amt += extra_d
						faces.append({"s": int(fd.s), "v": extra_d})
						if c.get("turn", {}) is Dictionary:
							if not c.turn.has("once"):
								c.turn.once = {}
							c.turn.once.bombard = true
						log_line("  A d%d comes up %d: Spell Bombardment adds another (+%d)." % [int(fd.s), int(fd.s), extra_d])
						break
		if ctx.get("meta", "") == "empowered":
			# Reroll the lowest dice (up to CHA mod) and keep the new values.
			var rolls: Array = r.rolls.duplicate()
			rolls.sort()
			var n = mini(maxi(1, int(c.mods.cha)), rolls.size())
			for i in n:
				var sides = 0
				for t in Dice.parse(p.dice):
					if t.has("s"): sides = int(t.s)
				if sides > 0 and rolls[i] < (sides + 1) / 2.0:
					amt += Dice.d(sides) - int(rolls[i])
		out.append({"amount": amt, "type": p.type})
	if not out.is_empty() and not ctx.get("objects_only", false):
		out[0].amount = int(out[0].amount) + _magical_inspiration(c, ctx, false)
	_damage_dice_event(c, {}, faces, out, crit)
	return out

## Magical Inspiration (bard 2nd, TCoE): a creature holding a Bardic Inspiration die from a bard who has the feature
## may add the die to one target's damage or healing from a spell it casts. A player is asked; an automatic user keeps
## the die for a roll unless it gets a downed ally back up. Returns what to add (0 if unused).
func _magical_inspiration(c: Dictionary, ctx: Dictionary, healing: bool, t: Dictionary = {}) -> int:
	if not ctx.get("mi_ok", false) or ctx.get("mi_done", false):
		return 0
	for e in c.get("effects", []):
		if e.get("tag", "") != "bardic_inspiration" or not C(str(e.get("src", ""))).get("features", {}).has("magical_inspiration"):
			continue
		var auto: bool = healing and not t.is_empty() and int(t.get("hp", 1)) <= 0
		if fix_use(c, "magical_inspiration", auto, "Add your Bardic Inspiration die to this spell's %s (Magical Inspiration)?" % ("healing" if healing else "damage")):
			ctx.mi_done = true
			var b: int = int(Dice.roll(str(e.get("die", "1d6"))).total)
			remove_effect(c, e.eid)
			log_line("  %s adds Bardic Inspiration: +%d %s." % [nm(c), b, "healing" if healing else "damage"])
			return b
		return 0
	return 0

func _spell_targets_area(c: Dictionary, sp: Dictionary, cbd: Dictionary, ctx: Dictionary) -> Array:
	var area: Dictionary = cbd.get("area", {})
	var tgt: String = cbd.get("target", "")
	var from_self = tgt == "self_area" or area.get("shape", "") in ["cone", "line", "emanation"]
	var origin: Dictionary = c
	# Illusory Dragon breathes from where the dragon is, not from the caster.
	if ctx.get("origin_cell", null) is Vector2i:
		origin = {"id": "", "pos": ctx.origin_cell, "sz": 1, "size": "medium", "form": {}}
	var cells = area_cells(origin, area, ctx.cell, from_self)
	ctx.cells = cells
	var color = _dmg_color(cbd.get("damage", [{"type": "force"}]))
	fx("area", c.pos, ctx.cell, color, cells, _dmg_sfx(cbd.get("damage", [])))
	var victims = creatures_in_cells(cells, c.id if from_self else "", area_band(origin, area, ctx.cell, from_self))
	# "Each creature of your choice" areas (Word of Radiance, Destructive Wave) spare the caster's side.
	if cbd.get("enemies_only", false):
		victims = victims.filter(func(v): return hostile(c, v))
	# Sculpt Spells / Careful Spell protect allies.
	if (c.features.has("sculpt_spells") and sp.get("school", "") == "evocation") or ctx.meta == "careful":
		var spared = 0
		var limit = 1 + int(sp.level) if ctx.meta != "careful" else maxi(1, int(c.mods.cha))
		var keep: Array = []
		for v in victims:
			if not hostile(c, v) and spared < limit:
				spared += 1
				log_line("  %s is shielded from the spell." % nm(v))
				continue
			keep.append(v)
		victims = keep
	return victims

func _generic_spell(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> void:
	var upl: int = ctx.upl
	# Areas that grow with the slot (Fog Cloud +20 ft, Confusion +5 ft radius per level).
	if int(cbd.get("area_per_slot", 0)) > 0 and upl > 0 and not cbd.get("area", {}).is_empty():
		cbd = cbd.duplicate(true)
		cbd.area.size = int(cbd.area.size) + int(cbd.area_per_slot) * upl
	var dc: int = ctx.dc
	var tgt: String = cbd.get("target", "self")
	var victims: Array = targets
	if not cbd.get("area", {}).is_empty() and tgt in ["point", "self_area", "self"] and cbd.get("aura", {}).is_empty():
		victims = _spell_targets_area(c, sp, cbd, ctx)
	elif tgt == "self":
		victims = [c] + ctx.get("share", [])   # a paladin's steed shares spells that target only the rider
	victims = _filter_spell_victims(c, cbd, victims)
	var dmg_parts = _spell_damage(c, sp, cbd, ctx)
	# Damaging areas break objects caught in them too (walls, crates, chests: MapObjects).
	# Armory chat 25: Shatter and fire that ignites flammable things break walls, trees and hedges (Breakable).
	if ctx.get("cells", null) is Array and not dmg_parts.is_empty() and cbd.get("attack", null) == null and (not MapObjects.list(s).is_empty() or MapObjects.BRK.on(s)):
		var octx: Dictionary = ctx.duplicate()
		octx.objects_only = true
		var oparts: Array = _roll_parts(c, dmg_parts, false, octx)
		if not MapObjects.list(s).is_empty():
			MapObjects.area_damage(self, ctx.cells, oparts, c)
		MapObjects.BRK.spell_walls(self, c, sp, ctx.cells, oparts)
	var spell_lv = int(sp.level)
	var kill_opts = {"spell": true, "spell_level": ctx.slot, "school": sp.get("school", "")}
	# A buff on the caster that comes with the spell (Draconic Transformation's flight).
	if cbd.get("self_effect", null) is Dictionary:
		var se = _make_effect(c, sp, cbd.self_effect, dc, "")
		add_effect(c, se)
	# --- attack-roll spells (with rays)
	if cbd.get("attack", null) != null and not victims.is_empty():
		var rays = int(cbd.get("rays", 1)) + int(cbd.get("rays_per_slot", 0)) * upl
		if cbd.get("beams_scale", false):
			var cl = int(c.get("cl", c.level))
			rays = 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
		elif not cbd.has("rays") and victims.size() > 1:
			# Multi-target attack spells (Steel Wind Strike) roll one attack per chosen creature.
			rays = victims.size()
		var atk = {"to_hit": ctx.attack, "melee": cbd.attack == "melee", "range": int(sp.range)}
		for i in rays:
			var t: Dictionary = victims[i % victims.size()]
			if not alive(t):
				continue
			fx("bolt", c.pos, t.pos, _dmg_color(cbd.get("damage", [{"type": "force"}])), [], _dmg_sfx(cbd.get("damage", [])))
			var r = roll_attack(c, t, atk, {"melee": cbd.attack == "melee", "spell": true})
			t = r.get("target", t)
			if r.hit:
				if not dmg_parts.is_empty():
					var o = kill_opts.duplicate()
					o.crit = r.crit
					o.attack = true
					o.melee = cbd.attack == "melee"
					var rolled_a = _roll_parts(c, dmg_parts, r.crit, ctx)
					rolled_a.append_array(_caster_riders(c, t, "spell_attack", r.crit))
					rolled_a.append_array(_spell_attack_riders(c, t, r.crit))
					apply_damage(t, rolled_a, c, o)
				# Ray of Sickness: the rider also needs a failed save ("effect_save").
				if cbd.get("effect_save", null) == null or (alive(t) and not saving_throw(t, str(cbd.effect_save), dc, c, {"spell": true, "cond": cbd.get("effect", {}).get("condition", "")})):
					_apply_spell_effect(c, sp, cbd, t, dc, ctx)
				_forced_move(c, t, cbd, center_of(c), upl)
				_gravity_well(c, t, cbd, ctx)
				if not ctx.has("hit_target"):
					ctx.hit_target = t.id
				if cbd.get("special", "") == "eldritch_blast" and "repelling_blast" in c.get("invocations", []) and alive(t):
					push_creature(t, center_of(c), 10)
				# Grasp of Hadar (XGtE): once a turn, a beam drags its target 10 ft toward the warlock.
				if cbd.get("special", "") == "eldritch_blast" and "grasp_of_hadar" in c.get("invocations", []) and alive(t) and _once_per_turn_free(c, "grasp_of_hadar"):
					_use_once_per_turn(c, "grasp_of_hadar")
					pull_creature(t, center_of(c), 10)
				# Lance of Lethargy (XGtE): once a turn, a beam slows its target by 10 ft until the end of the warlock's next turn.
				if cbd.get("special", "") == "eldritch_blast" and "lance_of_lethargy" in c.get("invocations", []) and alive(t) and _once_per_turn_free(c, "lance_of_lethargy"):
					_use_once_per_turn(c, "lance_of_lethargy")
					remove_effects_where(t, func(e): return e.get("tag", "") == "lethargy" and e.get("src", "") == c.id)
					add_effect(t, {"name": "Lance of Lethargy", "tag": "lethargy", "src": c.id, "mods": {"speed": -10}, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
					log_line("  %s is slowed by 10 ft." % nm(t))
				# Opportunist (Way of Shadow 17th) answers a spell attack that hits, too.
				_opportunist(c, t)
			elif cbd.get("half_on_miss", false) and not dmg_parts.is_empty():
				# Melf's Acid Arrow: a miss still splashes half the initial damage (and nothing later).
				var halfp = _roll_parts(c, dmg_parts, false, ctx)
				for p in halfp:
					p.amount = int(p.amount) / 2
				apply_damage(t, halfp, c, kill_opts)
			# Ice Knife: the shard bursts around the target whether it hit or not.
			if cbd.get("burst", null) is Dictionary:
				_burst(c, sp.id, t.pos, cbd.burst, dc, upl)
			# Glorious Defense's counter and Soul of Vengeance answer spell attacks too.
			_after_attack(c, t, r)
		_start_sustain(c, sp, cbd, ctx, ctx.get("hit_target", ""))
		return
	# --- magic missile style darts
	if int(cbd.get("darts", 0)) > 0:
		_sp_magic_missile(c, sp, cbd, victims, ctx)
		return
	# --- saving-throw spells
	if cbd.get("save", null) != null:
		var first_failed: bool = false
		var center: Vector2 = Vector2(ctx.cell) + Vector2(0.5, 0.5) if tgt == "point" else center_of(c)
		# A spell that hits several creatures at once (Fireball, Sacred Flame twinned...) rolls its
		# damage once; each creature then takes all, half or none of that roll by its own save.
		var shared: Array = _roll_parts(c, dmg_parts, false, ctx) if not dmg_parts.is_empty() else []
		for t in victims:
			if not alive(t):
				continue
			if tgt in ["enemy", "creature"]:
				fx("bolt", c.pos, t.pos, _dmg_color(cbd.get("damage", [{"type": "force"}])), [], _dmg_sfx(cbd.get("damage", [])))
			var ok: bool
			# Willing creatures can choose to fail (Levitate, Vortex Warp on an ally).
			if cbd.get("save_only_hostile", false) and not hostile(c, t):
				ok = false
			else:
				var sopts := {"spell": true, "cond": cbd.get("effect", {}).get("condition", ""), "heightened": ctx.meta == "heightened" and t == victims[0], "dmg_type": dmg_parts[0].type if dmg_parts.size() > 0 else ""}
				# Walls in the way give cover on a DEX save: from the area's point of origin, or from the caster for
				# a spell aimed at one creature. Sacred Flame ignores cover.
				if sp.id != "sacred_flame":
					if tgt == "point" or cbd.has("area"):
						sopts.cover_from = center
					else:
						sopts.cover_by = c
				ok = saving_throw(t, cbd.save, dc, c, sopts)
			if t == victims[0]:
				first_failed = not ok
			if not dmg_parts.is_empty():
				var rolled: Array = shared.duplicate(true)
				var half: bool = cbd.get("half_on_save", false) or (spell_lv == 0 and c.features.has("potent_cantrip"))
				var always: bool = cbd.get("no_save_damage", false)  # Feeblemind: the damage lands either way
				if always:
					pass
				elif cbd.save == "dex" and t.features.has("evasion") and half:
					for p in rolled:
						p.amount = 0 if ok else p.amount / 2
				elif ok:
					for p in rolled:
						p.amount = p.amount / 2 if half else 0
				if not ok or half or always:
					rolled.append_array(_caster_riders(c, t, "spell", false))
					var dopts: Dictionary = kill_opts.duplicate()
					if cbd.has("min_hp"):
						dopts.min_hp = int(cbd.min_hp)
					var lost: int = apply_damage(t, rolled, c, dopts)
					if cbd.get("drain", false) and lost > 0:
						heal_creature(c, lost / 2, c, sp.name)
					# Harm: a failed save also cuts the hit point maximum by the damage taken.
					if not ok and cbd.get("reduce_max_hp", false) and lost > 0 and alive(t):
						var cut: int = mini(lost, int(t.max_hp) - 1)
						t.max_hp = int(t.max_hp) - cut
						t.max_hp_cut = int(t.get("max_hp_cut", 0)) + cut
						t.hp = mini(int(t.hp), int(t.max_hp))
						log_line("  %s's hit point maximum drops by %d." % [nm(t), cut])
			if not ok:
				_apply_spell_effect(c, sp, cbd, t, dc, ctx)
				_forced_move(c, t, cbd, center, upl)
				_gravity_well(c, t, cbd, ctx)
				if cbd.get("flee", false):
					_flee(t, c)
			elif cbd.get("save_ends_spell", false) and victims.size() == 1 and sp.get("concentration", false):
				# Enervation: a successful save ends the spell.
				end_concentration(c, true)
		if cbd.has("sustain") and not victims.is_empty() and first_failed:
			_start_sustain(c, sp, cbd, ctx, victims[0].id)
		_spell_zone(c, sp, cbd, ctx)
		return
	# --- automatic damage (no attack/save)
	if not dmg_parts.is_empty() and cbd.get("zone", {}).is_empty() and cbd.get("aura", {}).is_empty():
		var rolled_all: Array = _roll_parts(c, dmg_parts, false, ctx)
		for t in victims:
			apply_damage(t, rolled_all.duplicate(true), c, kill_opts)
	# --- healing
	if cbd.has("heal"):
		var heal_dice: String = cbd.heal
		if int(ctx.upl) > 0 and cbd.get("upcast_heal", "") != "":
			heal_dice = Dice.add(heal_dice, Dice.times(cbd.upcast_heal, ctx.upl))
		if cbd.get("add_mod", false):
			heal_dice = Dice.add(heal_dice, str(_spell_mod(c, ctx)))
		# Enhanced Bond (Wildfire 6th): with the wildfire spirit out, a spell's healing roll gains 1d8.
		if c.features.has("enhanced_bond") and not _wildfire_spirit_of(c).is_empty() and sp.id != "aid":
			heal_dice = Dice.add(heal_dice, "1d8")
		var area_heal: bool = not cbd.get("area", {}).is_empty()
		var healed_other := false
		for t in victims:
			if not alive(t):
				continue
			# Area healing (Healing Spirit) only mends the caster's side.
			if area_heal and hostile(c, t):
				continue
			# Cure Wounds, Healing Word and their mass and prayer versions don't work on undead or constructs.
			if sp.id in NO_UNDEAD_HEALING and str(t.get("type", "")) in ["undead", "construct"]:
				log_line("  %s has no effect on %s." % [sp.name, nm(t)])
				continue
			var amt: int
			if sp.id == "aid":
				# Aid raises the hit point maximum (and current HP) rather than restoring hit points, so healing
				# boosts (Disciple of Life, Supreme Healing, Blessed Healer) don't apply to it.
				amt = Dice.roll(heal_dice).total
				# A new casting replaces the old bonus rather than stacking.
				t.max_hp = int(t.max_hp) - int(t.get("aid_bonus", 0)) + amt
				t.aid_bonus = amt
				t.hp = mini(int(t.hp), int(t.max_hp))
			else:
				amt = spell_heal_amount(c, t, heal_dice, int(ctx.slot) if spell_lv > 0 else 0)
				if c.features.has("alchemical_savant") and ctx.entry.get("class", "") == "artificer":
					amt += maxi(1, int(c.mods.int))
				amt += _magical_inspiration(c, ctx, true, t)
				amt += Inventory.TC.heal_bonus(self, c, str(ctx.entry.get("class", "")))   # Moon Sickle
			if heal_creature(t, amt, c, sp.name) > 0 and t.id != c.id and sp.id != "aid":
				healed_other = true
			fx("burst", t.pos, t.pos, "#7fdc7f")
		if healed_other and spell_lv > 0:
			blessed_healer(c, int(ctx.slot))
		_starry_chalice(c, victims)
	# --- temp hp
	if cbd.has("temp_hp"):
		var thp: String = cbd.temp_hp
		if int(ctx.upl) > 0 and cbd.get("upcast_temp_hp", "") != "":
			thp = Dice.add(thp, Dice.times(cbd.upcast_temp_hp, ctx.upl))
		for t in victims:
			grant_temp_hp(t, Dice.roll(thp).total, sp.name)
	# --- buffs and other effects
	if cbd.has("effect") and cbd.get("save", null) == null:
		for t in victims:
			_apply_spell_effect(c, sp, cbd, t, dc, ctx)
	if cbd.has("sustain") and not victims.is_empty():
		_start_sustain(c, sp, cbd, ctx, victims[0].id)
	# --- auras and zones
	if not cbd.get("aura", {}).is_empty():
		var aura: Dictionary = cbd.aura.duplicate(true)
		# Keep the spell's own effect on the caster (Warding Wind) apart from the aura marker.
		var aura_name: String = sp.name + " (aura)" if cbd.has("effect") else sp.name
		add_effect(c, {"name": aura_name, "spell": sp.id, "src": c.id, "aura": aura, "dc": dc, "upl": upl, "conc": sp.get("concentration", false),
			"rounds": maxi(1, int(sp.get("duration_rounds", 10))), "tick_cid": c.id, "tick_on": "start"})
		log_line("  An aura surrounds %s." % nm(c))
	_spell_zone(c, sp, cbd, ctx)

## HP a healing spell's `dice` restore to `t` when cast by `c` at slot level `slot` (0 for a cantrip):
## maximized by Supreme Healing (Life 17th), Circle of Mortality on a creature at 0 HP (Grave), or Beacon of Hope
## on the target; plus Disciple of Life's 2 + spell level for a spell of 1st level or higher.
func spell_heal_amount(c: Dictionary, t: Dictionary, dice: String, slot: int) -> int:
	var maxed: bool = c.get("features", {}).has("supreme_healing") or (c.get("features", {}).has("circle_of_mortality") and int(t.hp) <= 0) or mod_any(t, "max_heal") or ever_living_gift(t) \
		or Feywild.max_heal(self, c, t)   # a unicorn's domain: good healing good, maximised
	var hr: Dictionary = Dice.roll(dice, {"max": maxed})
	var amt: int = hr.total
	if not maxed:
		amt += _empowered_healing(c, hr)
	if c.get("features", {}).has("disciple_of_life") and slot > 0:
		amt += 2 + slot
	return amt

## Blessed Healer (Life 6th): a spell of 1st level or higher that healed someone else heals the cleric 2 + its level.
func blessed_healer(c: Dictionary, slot: int) -> void:
	if c.get("features", {}).has("blessed_healer") and slot > 0 and alive(c) and int(c.hp) < eff_max_hp(c):
		heal_creature(c, 2 + slot, c, "Blessed Healer")
	# Spirit Totem, unicorn (Shepherd 2nd): a healing spell also heals each ally in the aura by the druid level.
	if slot > 0:
		for e in c.get("effects", []):
			if e.get("tag", "") == "spirit_totem" and e.get("kind", "") == "unicorn" and e.get("at", null) is Vector2i:
				for o in allies_of(c):
					if alive(o) and o.hp > 0 and o.hp < eff_max_hp(o) and cheb(o.pos, e.at) * 5 <= 30:
						heal_creature(o, int(c.class_levels.get("druid", 2)), c, "Unicorn Spirit")

func _spell_zone(c: Dictionary, sp: Dictionary, cbd: Dictionary, ctx: Dictionary) -> void:
	if cbd.get("zone", {}).is_empty():
		return
	var cells: Array = ctx.get("cells", [])
	if cells.is_empty():
		cells = area_cells(c, cbd.get("area", {"shape": "sphere", "size": 5}), ctx.cell, cbd.get("target", "") == "self_area")
	# Zones last for the spell's duration (counted on the caster's turns); 0 = permanent terrain (Plant Growth).
	# "zones_extra" lays more triggers over the same cells (Hunger of Hadar: cold at the start of a turn,
	# acid at the end); those are hidden on the map so the area is drawn once.
	var datas: Array = [cbd.zone]
	datas.append_array(cbd.get("zones_extra", []))
	for i in datas.size():
		var zd: Dictionary = datas[i]
		var z = {"zid": new_id("z"), "src": c.id, "spell": sp.id, "name": sp.name, "cells": cells, "data": zd, "dc": ctx.dc,
			"upl": ctx.upl, "conc": sp.get("concentration", false), "rounds": maxi(0, int(sp.get("duration_rounds", 0))),
			"color": _dmg_color(zd.get("damage", cbd.get("damage", [{"type": "force"}]))),
			"center": ctx.cell, "area": cbd.get("area", {}), "self_area": cbd.get("target", "") == "self_area"}
		# Zones with a limited number of uses (Cordon of Arrows' four pieces, Healing Spirit's 1 + modifier).
		if zd.has("uses") or zd.get("uses_mod", false):
			var n: int = int(zd.get("uses", 0)) + int(zd.get("uses_per_slot", 0)) * int(ctx.upl)
			if zd.get("uses_mod", false):
				n = maxi(2, 1 + _spell_mod(c, ctx))
			z.uses = n
		if i > 0:
			z.hidden = true
		s.zones.append(z)
	log_line("  %s fills the area." % sp.name)
	# Armory chat 25: Earthquake shakes every structure in its area (Breakable.quake), now and on each of the caster's turns.
	if str(sp.get("id", "")) == "earthquake":
		MapObjects.BRK.quake(self, c, cells + MapObjects.BRK.radius_walls(self, ctx.cell, int(cbd.get("area", {}).get("size", 100)), corner_area(cbd.get("area", {}))), int(ctx.dc))

## Spells you keep using on later turns (Witch Bolt's action, Heat Metal's bonus action): remember the
## target on the caster's concentration, so the action is offered until the spell ends.
func _start_sustain(c: Dictionary, sp: Dictionary, cbd: Dictionary, ctx: Dictionary, tid: String) -> void:
	var su = cbd.get("sustain", null)
	if not su is Dictionary or tid == "" or c.conc.get("spell", "") != sp.id:
		return
	c.conc.sustain = {"spell": sp.id, "target": tid, "upl": int(ctx.upl), "dc": int(ctx.dc),
		"cast_serial": int(c.get("turn", {}).get("serial", -1))}

func _sustain_spell(c: Dictionary) -> void:
	var su: Dictionary = c.conc.get("sustain", {})
	var sp = Data.spell(su.get("spell", ""))
	var cbd: Dictionary = sp.get("combat", {}) if sp.get("combat", null) is Dictionary else {}
	var data: Dictionary = cbd.get("sustain", {})
	var t = C(su.get("target", ""))
	if sp.is_empty() or data.is_empty() or t.is_empty() or not alive(t):
		return
	if dist(c, t) > int(data.get("range", sp.get("range", 30))) or not los(c, t):
		log_line("%s is out of reach: %s ends." % [nm(t), sp.name])
		end_concentration(c, true)
		return
	log_line("%s sustains [b]%s[/b] on %s." % [nm(c), sp.name, nm(t)])
	var parts: Array = []
	var first = true
	for d in data.get("damage", []):
		var dice: String = d.dice
		if first and int(su.upl) > 0 and str(data.get("upcast", "")) != "":
			dice = Dice.add(dice, Dice.times(data.upcast, int(su.upl)))
		first = false
		parts.append({"amount": Dice.roll(dice).total, "type": d.type})
	fx("bolt", c.pos, t.pos, _dmg_color(data.get("damage", [{"type": "force"}])), [], _dmg_sfx(data.get("damage", [])))
	if not parts.is_empty():
		var lost: int = apply_damage(t, parts, c, {"spell": true, "spell_level": int(sp.level) + int(su.upl)})
		# Enervation: the caster regains half the necrotic damage dealt.
		if data.get("drain", false) and lost > 0:
			heal_creature(c, lost / 2, c, sp.name)
	if data.get("reapply_effect", false) and alive(t):
		_apply_spell_effect(c, sp, cbd, t, int(su.dc), {"upl": su.upl})

func _apply_spell_effect(c: Dictionary, sp: Dictionary, cbd: Dictionary, t: Dictionary, dc: int, ctx: Dictionary) -> void:
	var eff = cbd.get("effect", null)
	if not eff is Dictionary or eff.is_empty() or not alive(t):
		return
	var save_ab: String = str(cbd.get("save", ""))
	if save_ab == "" and cbd.get("effect_save", null) != null:
		save_ab = str(cbd.effect_save)
	var e = _make_effect(c, sp, eff, dc, save_ab)
	var upl: int = int(ctx.get("upl", 0))
	var slot: int = int(ctx.get("slot", int(sp.get("level", 0)) + upl))
	e.upl = upl
	if upl > 0:
		# Upcast smites hit harder (Searing Smite), and damage over time can scale too (Phantasmal Killer).
		# "upcast_every": the extra dice come every N slot levels (Spirit Shroud: 1d8 per two levels).
		var ex = e.mods.get("extra_damage", null)
		if ex is Dictionary and str(cbd.get("upcast_dice", "")) != "":
			var steps: int = upl / maxi(1, int(eff.get("upcast_every", 1)))
			if steps > 0:
				ex.dice = Dice.add(str(ex.dice), Dice.times(cbd.upcast_dice, steps))
		if e.has("tick_damage") and str(e.tick_damage.get("upcast", "")) != "":
			e.tick_damage.dice = Dice.add(str(e.tick_damage.dice), Dice.times(e.tick_damage.upcast, upl))
		# Numeric mods that grow per slot level (Ashardalon's Stride: +5 ft speed).
		for k in eff.get("mods_per_slot", {}):
			e.mods[k] = int(e.mods.get(k, 0)) + int(eff.mods_per_slot[k]) * upl
	# Stronger at set slot levels (Magic Weapon +2 at 4th, +3 at 6th; Elemental Weapon at 5th and 7th).
	for tier in eff.get("slot_tiers", []):
		if slot >= int(tier.get("slot", 99)):
			for k in tier.get("mods", {}):
				e.mods[k] = tier.mods[k].duplicate(true) if tier.mods[k] is Dictionary else tier.mods[k]
	# The caster picks the element (Protection from Energy, Elemental Weapon, Elemental Bane, Spirit Shroud).
	var dt_pick: String = str(ctx.get("opts", {}).get("dtype", ""))
	var choices: Array = cbd.get("choose_type", [])
	if dt_pick != "" and dt_pick in choices:
		if e.mods.get("extra_damage", null) is Dictionary:
			e.mods.extra_damage.type = dt_pick
		if e.mods.get("resist", null) is Array and e.mods.resist.size() == 1 and sp.get("id", "") != "fire_shield":
			e.mods.resist = [dt_pick]
		if e.mods.get("elemental_bane", null) is Dictionary:
			e.mods.elemental_bane.type = dt_pick
	# Fire Shield: the chill shield resists fire and lashes back with cold.
	if sp.get("id", "") == "fire_shield" and dt_pick == "cold":
		e.mods.resist = ["fire"]
		if e.has("retaliate"):
			e.retaliate.type = "cold"
		e.name = "Fire Shield (chill)"
	# "Until the end of its next turn" (Staggering Smite, Mind Whip): timed on the target's own turns.
	if eff.get("until_target_turn_end", false):
		e.tick_cid = t.id
		e.tick_on = "end"
		e.rounds = 2 if is_current(t) else 1
		e.outlived = true
	# A sealed-off space of the target's own (Maze, Resilient Sphere).
	if e.has("pocket"):
		e.pocket = "%s:%s" % [e.pocket, t.id]
	# Extra conditions that come with the effect (Hideous Laughter also knocks the target prone).
	for xc in eff.get("extra_conditions", []):
		var xe = _make_effect(c, sp, {"name": str(xc).capitalize(), "condition": xc}, dc, "")
		add_effect(t, xe)
	if e.has("breath"):
		# Dragon's Breath: the breath scales with the slot, and the caster picks the damage type.
		if upl > 0 and str(cbd.get("upcast_dice", "")) != "":
			e.breath.dice = Dice.add(str(e.breath.dice), Dice.times(cbd.upcast_dice, upl))
		var dt: String = str(ctx.get("opts", {}).get("dtype", ""))
		e.breath.type = dt if dt in ["acid", "cold", "fire", "lightning", "poison"] else str(e.breath.get("type", "fire"))
	add_effect(t, e)


## Starry Form dice: 1d8, 2d8 with Twinkling Constellations (Stars 10th).
func _star_die(c: Dictionary) -> String:
	return "2d8" if c.get("features", {}).has("twinkling_constellations") else "1d8"
func _starry_chalice(c: Dictionary, healed: Array) -> void:
	if not has_tag(c, "starry_chalice"):
		return
	var best = {}
	for o in allies_of(c):
		if dist(o, c) <= 30 and not o in healed and (best.is_empty() or float(o.hp) / o.max_hp < float(best.hp) / best.max_hp):
			best = o
	if not best.is_empty():
		heal_creature(best, Dice.roll("%s+%d" % [_star_die(c), int(c.mods.wis)]).total, c, "Starry Chalice")

# ---------------------------------------------------------------- special spell handlers (return true if fully handled)

## How many darts, rays or beams a spell action fires when cast with `slot` (0 for other spells).
## The caster aims each one: the chosen target list holds one entry per shot, repeats allowed.
func spell_shots(c: Dictionary, a: Dictionary, slot: int) -> int:
	var cb = Data.spell(a.get("spell", "")).get("combat", null)
	if not cb is Dictionary or cb.get("target", "") == "self":
		return 0
	var upl: int = maxi(0, slot - int(a.get("level", 0)))
	if int(cb.get("darts", 0)) > 0:
		return int(cb.darts) + int(cb.get("darts_per_slot", 1)) * upl
	if cb.get("beams_scale", false):
		var cl = int(c.get("cl", c.level))
		return 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	if cb.has("rays"):
		return int(cb.rays) + int(cb.get("rays_per_slot", 0)) * upl
	return 0

## Awakened Spellbook (Order of Scribes 2nd) for spells with their own damage code: a wizard spell cast with a
## slot takes the damage type the caster picked (opts.dtype) instead of `typ`.
func _book_type(c: Dictionary, ctx: Dictionary, typ: String) -> String:
	var dt := str(ctx.get("opts", {}).get("dtype", ""))
	if dt != "" and dt in Data.DAMAGE_TYPES and c.get("features", {}).has("awakened_spellbook") and int(ctx.get("slot", 0)) > 0 \
			and str(ctx.get("entry", {}).get("class", "wizard")) == "wizard":
		return dt
	return typ

## Darts go to the chosen targets in order (one entry per dart, so picking a creature twice sends it two).
## If fewer targets were picked than there are darts, the list repeats.
func _sp_magic_missile(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	if targets.is_empty():
		return true
	var darts = int(cbd.get("darts", 3)) + int(cbd.get("darts_per_slot", 1)) * int(ctx.upl)
	var asked: Dictionary = {}   # each target decides about Shield once, not once per dart
	for i in darts:
		var t: Dictionary = targets[i % targets.size()]
		if not alive(t):
			continue
		if t.get("tags", {}).has("mm_immune") or has_tag(t, "surge_shield"):
			log_line("  A dart melts into %s's Brooch of Shielding." % nm(t))
			continue
		if has_tag(t, "shield"):
			log_line("  A dart fizzles against %s's Shield." % nm(t))
			continue
		var first: bool = not asked.has(t.id)
		asked[t.id] = true
		if first and hostile(c, t) and fix_ready(t, "shield") and fix_use(t, "shield", true,
				"%s's Magic Missile is about to strike %s. Cast Shield? It stops every dart aimed at you." % [c.name, t.name]):
			pay_reaction_spell(t, "shield")
			use_reaction(t)
			add_effect(t, {"name": "Shield", "tag": "shield", "src": t.id, "mods": {"ac": 5}, "rounds": 1, "tick_cid": t.id, "tick_on": "start"})
			log_line("  %s casts Shield, absorbing the darts!" % nm(t))
			continue
		fx("bolt", c.pos, t.pos, "#c8a0ff")
		apply_damage(t, [{"amount": Dice.roll("1d4+1").total, "type": _book_type(c, ctx, "force")}], c, {"spell": true, "spell_level": ctx.slot})
	return true

func _sp_toll_the_dead(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var cl = int(c.get("cl", c.level))
	var n = 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	for t in targets:
		var die = 12 if t.hp < t.max_hp else 8
		fx("burst", t.pos, t.pos, "#8a4ac0")
		var flat = int(c.mods.wis) if c.features.has("potent_spellcasting") and ctx.entry.get("class", "") == "cleric" else 0
		if not saving_throw(t, "wis", ctx.dc, c, {"spell": true}):
			apply_damage(t, [{"amount": Dice.roll("%dd%d+%d" % [n, die, flat]).total, "type": "necrotic"}], c, {"spell": true})
		elif c.features.has("potent_cantrip"):
			apply_damage(t, [{"amount": Dice.roll("%dd%d" % [n, die]).total / 2, "type": "necrotic"}], c, {"spell": true})
	return true

func _sp_sleep(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var victims = _spell_targets_area(c, sp, cbd, ctx)
	var pool: int = Dice.roll(Dice.add("5d8", Dice.times("2d8", ctx.upl))).total
	log_line("  Sleep affects up to %d HP of creatures." % pool)
	victims.sort_custom(func(a, b): return a.hp < b.hp)
	for t in victims:
		if t.hp <= 0 or has_cond(t, "unconscious"):
			continue
		if t.type in ["undead", "construct"] or t.tags.has("fey_ancestry") or t.tags.has("sentrys_rest") or "charmed" in t.cond_immune:
			continue
		if t.hp > pool:
			break
		pool -= t.hp
		add_effect(t, {"name": "Magical Sleep", "cond": "unconscious", "src": c.id, "spell": "sleep", "rounds": 10, "tick_cid": c.id, "end_on_damage": true})
		log_line("  %s falls asleep." % nm(t))
	return true

func _sp_color_spray(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var victims = _spell_targets_area(c, sp, cbd, ctx)
	var pool: int = Dice.roll(Dice.add("6d10", Dice.times("2d10", ctx.upl))).total
	victims.sort_custom(func(a, b): return a.hp < b.hp)
	for t in victims:
		if t.hp > pool or has_cond(t, "blinded") or t.hp <= 0:
			continue
		pool -= t.hp
		add_effect(t, {"name": "Dazzled", "cond": "blinded", "src": c.id, "spell": "color_spray", "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
	return true

func _sp_eldritch_blast(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return false  # generic path handles beams, agonizing and repelling blast

func _sp_chromatic_orb(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return false  # generic path honours opts.dtype

func _sp_misty_step(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	if not teleport(c, ctx.cell):
		log_line("  The destination is blocked.")
	else:
		log_line("  %s vanishes in silvery mist and reappears." % nm(c))
	return true

func _sp_dimension_door(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return _sp_misty_step(c, sp, cbd, targets, ctx)

func _sp_thunder_step(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var origin: Vector2i = c.pos
	var victims: Array = []
	for o in all_combatants():
		if alive(o) and o.id != c.id and dist(c, o) <= 10:
			victims.append(o)
	if not teleport(c, ctx.cell):
		log_line("  The destination is blocked.")
		return true
	fx("area", origin, origin, "#7aa8ff", area_cells({"pos": origin, "size": 1, "form": {}}, {"shape": "emanation", "size": 10}, origin, true))
	var dice = Dice.add("3d10", Dice.times("1d10", ctx.upl))
	# One roll for every creature caught (Destructive Wrath can max it).
	var roll3: int = roll_storm(c, dice, "thunder", false)
	for t in victims:
		var ok = saving_throw(t, "con", ctx.dc, c, {"spell": true})
		var amt: int = roll3
		apply_damage(t, [{"amount": amt / 2 if ok else amt, "type": _book_type(c, ctx, "thunder")}], c, {"spell": true})
	return true

func _sp_thunderwave(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var victims = _spell_targets_area(c, sp, cbd, ctx)
	var dice = Dice.add("2d8", Dice.times("1d8", ctx.upl))
	# One roll for every creature caught (Destructive Wrath can max it).
	var roll2: int = roll_storm(c, dice, "thunder", false)
	for t in victims:
		var ok = saving_throw(t, "con", ctx.dc, c, {"spell": true})
		var amt: int = roll2
		apply_damage(t, [{"amount": amt / 2 if ok else amt, "type": _book_type(c, ctx, "thunder")}], c, {"spell": true})
		if not ok and alive(t):  # 2014 Thunderwave pushes creatures of any size
			push_creature(t, center_of(c), 10)
	return true

func _blade_cantrip(c: Dictionary, targets: Array, ctx: Dictionary, kind: String) -> bool:
	if targets.is_empty():
		return true
	var t: Dictionary = targets[0]
	var atk = best_melee(c)
	if atk.is_empty() or dist(c, t) > int(atk.get("reach", 5)):
		log_line("  You need a melee weapon and a target within reach.")
		return true
	var cl = int(c.get("cl", c.level))
	var tier = (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	var r = roll_attack(c, t, atk, {"melee": true})
	t = r.get("target", t)
	if not r.hit:
		return true
	var parts = weapon_damage(c, t, atk, r, {})
	if kind == "booming" and tier > 0:
		parts.append({"amount": Dice.roll("%dd8" % tier, {"crit": r.crit}).total, "type": "thunder"})
	if kind == "green" and tier > 0:
		parts.append({"amount": Dice.roll("%dd8" % tier, {"crit": r.crit}).total, "type": "fire"})
	apply_damage(t, parts, c, {"attack": true, "melee": true, "magic": atk.get("magic", false), "crit": r.crit})
	if kind == "booming" and alive(t):
		add_effect(t, {"name": "Booming Blade", "tag": "booming_blade", "src": c.id, "dice": "%dd8" % (tier + 1), "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	if kind == "green":
		for o in enemies_of(c):
			if o.id != t.id and dist(o, t) <= 5 and dist(c, o) <= 5 + 30:
				var dmg: int = int(ctx.entry.get("mod", 0)) + (Dice.roll("%dd8" % tier).total if tier > 0 else 0)
				fx("bolt", t.pos, o.pos, "#7aff7a", [], "fire")
				apply_damage(o, [{"amount": maxi(0, dmg), "type": "fire"}], c, {"spell": true})
				break
	return true

func _sp_booming_blade(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return _blade_cantrip(c, targets, ctx, "booming")

func _sp_green_flame_blade(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return _blade_cantrip(c, targets, ctx, "green")

func _sp_hunters_mark(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		var e = _make_effect(c, sp, cbd.get("effect", {"name": sp.name}), ctx.dc, "")
		e.tag = sp.id
		add_effect(t, e)
		log_line("  %s is marked." % nm(t))
	return true

func _sp_hex(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return _sp_hunters_mark(c, sp, cbd, targets, ctx)

## Identify's choices: [["<holder id>|<uid>", label], ...]: the unknown items of the caster and of allies within
## 5 ft first, then every other magic item they carry (not spell scrolls).
func identify_choices(c: Dictionary) -> Array:
	var holders: Array = [c]
	for o in all_combatants():
		if o.id != c.id and alive(o) and o.get("inventory", null) is Array and not hostile(c, o) and o.has("pos") and c.has("pos") and dist(c, o) <= 5:
			holders.append(o)
	var first: Array = []
	var rest: Array = []
	for h in holders:
		for e in h.inventory:
			var d := Inventory.def(e)
			if not Inventory.identifiable(d):
				continue
			var lbl := Inventory.display_name(e) + ("" if h.id == c.id else " (%s's)" % str(h.name))
			if Inventory.unknown(e):
				first.append(["%s|%s" % [str(h.id), str(e.uid)], lbl])
			else:
				rest.append(["%s|%s" % [str(h.id), str(e.uid)], lbl])
	return first + rest

## Identify (PHB p.252): the touched magic item's properties and how to use it, how many charges it has and
## whether it needs attunement. It sees through a Potion of Poison's illusion (not Dust of Sneezing and Choking).
func _sp_identify(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var pick := str(ctx.get("opts", {}).get("item", ""))
	var choices := identify_choices(c)
	if pick == "" and not choices.is_empty():
		pick = str(choices[0][0])
	if not choices.any(func(ch): return str(ch[0]) == pick):
		log_line("  [color=#888]There's no magic item within reach to study.[/color]")
		return true
	var h: Dictionary = C(pick.get_slice("|", 0))
	var e := Inventory.find(h, pick.get_slice("|", 1))
	var was := Inventory.display_name(e)
	var got := Inventory.identify_entry(h, e, "identify")
	var bits: PackedStringArray = []
	if got.has("charges") and Inventory.def(got).has("charges"):
		bits.append("%d charge%s left" % [int(got.charges), "" if int(got.charges) == 1 else "s"])
	if Inventory.needs_attunement(got):
		bits.append("it needs attunement")
	var now := Inventory.display_name(got)
	if now == was:
		log_line("  %s studies the %s: it is what it seems%s." % [nm(c), was.to_lower(), (" (%s)" % ", ".join(bits)) if not bits.is_empty() else ""])
	else:
		log_line("  [color=#c8a0ff]%s studies the %s: it is %s%s.[/color]" % [nm(c), was.to_lower().trim_prefix("unknown "), Inventory._a(now), (" (%s)" % ", ".join(bits)) if not bits.is_empty() else ""])
	h.gear_dirty = true
	return true

func _sp_spiritual_weapon(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var dice = Dice.add("1d8+%d" % _spell_mod(c, ctx), Dice.times("1d8", int(ctx.upl) / 2))
	add_effect(c, {"name": "Spiritual Weapon", "tag": "spiritual_weapon", "src": c.id, "spell": sp.id, "attack": ctx.attack, "dice": dice, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
	if not targets.is_empty():
		var t: Dictionary = targets[0]
		var atk = {"to_hit": ctx.attack, "melee": true, "reach": 60, "damage": [{"dice": dice, "type": "force"}], "magic": true, "spell_attack": true}
		fx("slash", c.pos, t.pos, "#fff2a8")
		var r = roll_attack(c, t, atk, {"melee": true, "spell": true})
		t = r.get("target", t)
		if r.hit:
			apply_damage(t, [{"amount": Dice.roll(dice, {"crit": r.crit}).total, "type": "force"}], c, {"spell": true, "attack": true, "crit": r.crit})
	return true

func _sp_vampiric_touch(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var dice = Dice.add("3d6", Dice.times("1d6", ctx.upl))
	add_effect(c, {"name": "Vampiric Touch", "tag": "vampiric_touch", "src": c.id, "spell": sp.id, "conc": true, "attack": ctx.attack, "dice": dice, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
	if not targets.is_empty():
		_attack_with(c, targets[0], {"to_hit": ctx.attack, "melee": true, "reach": 5, "damage": [{"dice": dice, "type": _book_type(c, ctx, "necrotic")}], "magic": true, "spell_attack": true, "drain": true})
	return true

## The caster holds three stones (a "magic_stone" effect with "uses"). Anyone holding one can throw it;
## stones can be dropped, picked up and passed around (see _stone_actions). Whoever throws it, the attack
## uses the caster's spell attack bonus and spellcasting modifier, which are stored with the stone.
## Casting it again ends the spell on any stones still enchanted from before.
func _sp_magic_stone(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	_end_magic_stones(c.id)
	add_effect(c, {"name": "Magic Stones", "tag": "magic_stone", "src": c.id, "spell": sp.id, "attack": ctx.attack, "dice": "1d6+%d" % _spell_mod(c, ctx), "uses": 3, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
	log_line("  Three pebbles glow with power.")
	return true

## Stones from `src_id`'s casting still enchanted: carried by anyone or lying on the ground.
func magic_stones_in_play(src_id: String) -> int:
	var n = 0
	for o in all_combatants():
		for e in o.effects:
			if e.get("tag", "") == "magic_stone" and e.get("src", "") == src_id:
				n += int(e.get("uses", 0))
	for it in ground_items():
		if it.get("kind", "") == "magic_stone" and it.get("src", "") == src_id:
			n += 1
	return n

## The magic-stone effect `c` carries with this eid (or its first one), or {}.
func _held_stone(c: Dictionary, eid: String) -> Dictionary:
	var first = {}
	for e in c.effects:
		if e.get("tag", "") != "magic_stone":
			continue
		if e.get("eid", "") == eid:
			return e
		if first.is_empty():
			first = e
	return first

## `c` takes hold of one stone described by `stone` (a ground item or another holder's effect): it joins
## the stones `c` already carries from the same casting, keeping the caster's attack numbers and timer.
func _take_stone(c: Dictionary, stone: Dictionary) -> void:
	var src: String = str(stone.get("src", ""))
	for e in c.effects:
		if e.get("tag", "") == "magic_stone" and e.get("src", "") == src:
			e.uses = int(e.uses) + 1
			e.rounds = maxi(int(e.get("rounds", 1)), int(stone.get("rounds", 1)))
			return
	add_effect(c, {"name": "Magic Stones", "tag": "magic_stone", "src": src, "spell": stone.get("spell", "magic_stone"),
		"attack": int(stone.attack), "dice": str(stone.dice), "uses": 1, "rounds": int(stone.get("rounds", 10)), "tick_cid": src, "tick_on": "start"})

func _end_magic_stones(src_id: String) -> void:
	var n: int = magic_stones_in_play(src_id)
	if n > 0:
		log_line("  The %d stone%s from the earlier casting lose%s their magic." % [n, "" if n == 1 else "s", "s" if n == 1 else ""])
	for o in all_combatants():
		remove_effects_where(o, func(e): return e.get("tag", "") == "magic_stone" and e.get("src", "") == src_id)
	s.items = ground_items().filter(func(it): return not (it.get("kind", "") == "magic_stone" and it.get("src", "") == src_id))

## Animate Objects: ten units of objects (+2 per slot level above 5th) come to life around the chosen point.
## Tiny and Small count as one unit, Medium two, Large four, Huge eight; ctx.opts.obj_size picks the size.
## They share the caster's initiative (acting right after it) and fall lifeless when concentration ends.
func _sp_animate_objects(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var size: String = str(ctx.opts.get("obj_size", "tiny"))
	if not CombatantFactory.ANIMATED_OBJECTS.has(size):
		size = "tiny"
	var count: int = animated_object_count(size, int(ctx.upl))
	if count <= 0:
		log_line("  Not enough objects of that size can be animated.")
		end_concentration(c, true)
		return true
	var made: Array = []
	var at: Vector2i = ctx.cell
	for i in count:
		var o = CombatantFactory.animated_object(new_id("s"), c, size, i + 1)
		var spot = _free_spot_near(at, int(o.sz))
		if spot.x < 0:
			break
		o.pos = spot
		o.conc_summon = c.id + ":" + sp.id
		o.init = int(c.get("init", 0))
		s.combatants[o.id] = o
		made.append(o)
	_join_after_caster(c, made)
	# The spell lasts up to a minute: this marker counts it down and takes the objects with it.
	add_effect(c, {"name": "Animate Objects", "tag": "animate_objects", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
	fx("burst", at, at, "#d8b070", [], "buff")
	log_line("  %d %s object%s spring%s to life." % [made.size(), size, "" if made.size() == 1 else "s", "s" if made.size() == 1 else ""])
	return true

## Summons made mid-fight take their turns right after the caster's own entry and any companions
## already following it (they share the caster's initiative).
func _join_after_caster(c: Dictionary, made: Array) -> void:
	if not s.in_combat:
		return
	var idx: int = s.order.find(c.id)
	var ins: int = (idx if idx >= 0 else int(s.turn)) + 1
	while ins < s.order.size() and C(s.order[ins]).get("summoner", "") == c.id:
		ins += 1
	for o in made:
		o.turn = new_turn(o)
		s.order.insert(ins, o.id)
		ins += 1

## Tiny Servant (XGtE, 3rd level, 1 minute casting time, touch, 8 hours, no concentration): one Tiny object
## per casting plus two for each slot level above 3rd. The casting time keeps it out of combat; servants made
## beforehand join the fight right after their caster. Each casting's servants revert to objects when its
## 8 hours run out (a marker effect on the caster) or when they drop to 0 HP. Casting it again doesn't end
## earlier servants. The caster commands them (bonus action in the rules); here the owner plays their turns.
func _sp_tiny_servant(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var count: int = tiny_servant_count(int(ctx.upl))
	var group: String = new_id("g")
	var made: Array = []
	var n0: int = 0
	for o in all_combatants():
		if o.get("servant", false) and o.get("summoner", "") == c.id:
			n0 += 1
	var at: Vector2i = ctx.cell
	for i in count:
		var o = CombatantFactory.tiny_servant(new_id("s"), c, n0 + i + 1)
		var spot = _free_spot_near(at, 1)
		if spot.x < 0:
			break
		o.pos = spot
		o.summon_group = group
		o.init = int(c.get("init", 0))
		s.combatants[o.id] = o
		made.append(o)
	_join_after_caster(c, made)
	# One marker per casting, named after its servants (add_effect would merge same-named markers).
	var label: String = "Tiny Servant %d" % (n0 + 1) if made.size() <= 1 else "Tiny Servants %d-%d" % [n0 + 1, n0 + made.size()]
	add_effect(c, {"name": label, "tag": "tiny_servant", "src": c.id, "spell": sp.id, "summon_group": group,
		"rounds": int(sp.get("duration_rounds", 4800)), "tick_cid": c.id, "tick_on": "start"})
	fx("burst", at, at, "#d8b070", [], "buff")
	log_line("  %d tiny object%s sprout%s little legs and stand%s ready to serve." % [made.size(), "" if made.size() == 1 else "s", "s" if made.size() == 1 else "", "s" if made.size() == 1 else ""])
	return true

func tiny_servant_count(upl: int) -> int:
	return 1 + 2 * maxi(0, upl)

func animated_object_count(size: String, upl: int) -> int:
	var st: Dictionary = CombatantFactory.ANIMATED_OBJECTS.get(size, {"units": 1})
	return (10 + 2 * maxi(0, upl)) / int(st.units)

## The nearest cell to `p` (p itself first) where a creature `sz` cells wide fits; (-1, -1) if none within 6 cells.
## wet: every one of its cells must be water (a quipper, a sea horse).
func _free_spot_near(p: Vector2i, sz: int, wet := false) -> Vector2i:
	for r in range(0, 7):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q = p + Vector2i(dx, dy)
				var ok = true
				for ox in sz:
					for oy in sz:
						var w = q + Vector2i(ox, oy)
						if not in_bounds(w) or blocks_move(w) or not creature_at(w).is_empty() or (wet and cell(w) != WATER):
							ok = false
				if ok:
					return q
	return Vector2i(-1, -1)

func _sp_mage_armor(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		if t.get("armored", false):
			log_line("  Mage Armor has no effect on armored creatures.")
			continue
		add_effect(t, {"name": "Mage Armor", "tag": "mage_armor", "src": c.id, "spell": sp.id, "mods": {"set_ac": 13 + int(t.mods.dex)}, "rounds": 4800, "tick_cid": c.id})
	return true

## Pass without Trace: for an hour the caster and its companions within 30 ft have +10 on Stealth checks
## (EngineBase.pass_without_trace reads the tag) and leave no tracks.
func _sp_pass_without_trace(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	remove_effects_where(c, func(e): return e.get("tag", "") == "pass_without_trace")
	add_effect(c, {"name": sp.name, "tag": "pass_without_trace", "src": c.id, "spell": sp.id, "conc": sp.get("concentration", false),
		"rounds": maxi(1, int(sp.get("duration_rounds", 600))), "tick_cid": c.id, "tick_on": "end"})
	log_line("  A veil of shadow and silence: %s and companions within 30 ft have +10 on Stealth checks and can't be tracked." % nm(c))
	return true

## Spells and features whose lasting effect is a curse (Remove Curse ends them).
const CURSE_SPELLS := ["bestow_curse", "hex", "hexblades_curse", "eyebite", "geas"]
const CURSE_TAGS := ["hex", "hexblade_curse", "cursed"]

## Remove Curse (touch): every curse on the creature ends, and its attunement to any cursed item breaks so
## the item can be put down.
func _sp_remove_curse(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		var ended: PackedStringArray = []
		for e in t.effects.duplicate():
			if not (str(e.get("spell", "")) in CURSE_SPELLS or str(e.get("tag", "")) in CURSE_TAGS or e.get("curse", false)):
				continue
			ended.append(str(e.get("name", "a curse")))
			# A curse its caster concentrates on (Hex, Bestow Curse) ends for the caster too.
			var by: Dictionary = C(str(e.get("src", "")))
			if e.get("conc", false) and not by.is_empty() and str(by.get("conc", {}).get("spell", "")) == str(e.get("spell", "")):
				end_concentration(by, true)
			t.effects.erase(e)
		for item in Inventory.break_curses(t):
			ended.append("the hold of %s" % item)
		# Lycanthropy (Monster Manual): Remove Curse lifts it, and the alignment it took comes back.
		var lycan := str(t.get("lycanthropy", {}).get("name", "")) if lycanthrope(t) else ""
		if cure_lycanthropy(t):
			ended.append("%s lycanthropy" % lycan)
		if ended.is_empty():
			log_line("  %s carries no curse the spell can find." % nm(t))
		else:
			log_line("  [color=#7fdc7f]The curse on %s is lifted: %s.[/color]" % [nm(t), ", ".join(ended)])
			float_text(t.id, "Curse removed", "#7fdc7f")
		sync_move(t)
	return true

func _sp_shield(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	add_effect(c, {"name": "Shield", "tag": "shield", "src": c.id, "mods": {"ac": 5}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	return true

func _sp_armor_of_agathys(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var v = 5 * maxi(1, int(ctx.slot))
	grant_temp_hp(c, v, sp.name)
	add_effect(c, {"name": "Armor of Agathys", "tag": "armor_of_agathys", "src": c.id, "value": v, "rounds": 600, "tick_cid": c.id})
	return true

func _sp_heroism(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		add_effect(t, {"name": "Heroism", "tag": "heroism", "src": c.id, "spell": sp.id, "conc": true, "value": maxi(1, _spell_mod(c, ctx)), "rounds": 10, "tick_cid": c.id})
		grant_temp_hp(t, maxi(1, _spell_mod(c, ctx)), "Heroism")
	return true

func _sp_mirror_image(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	add_effect(c, {"name": "Mirror Image", "tag": "mirror_image", "src": c.id, "images": 3, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_blur(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	add_effect(c, {"name": "Blur", "src": c.id, "spell": sp.id, "conc": true, "mods": {"grants_disadvantage": true}, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_invisibility(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		add_effect(t, {"name": "Invisible", "cond": "invisible", "breaks": true, "src": c.id, "spell": sp.id, "conc": true, "rounds": 600, "tick_cid": c.id})
	return true

func _sp_greater_invisibility(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		add_effect(t, {"name": "Greater Invisibility", "cond": "invisible", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_haste(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		add_effect(t, {"name": "Hasted", "tag": "haste", "src": c.id, "spell": sp.id, "conc": true, "mods": {"ac": 2, "speed_mult": 2}, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_slow(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var victims = targets
	if not cbd.get("area", {}).is_empty():
		victims = _spell_targets_area(c, sp, cbd, ctx).filter(func(o): return hostile(c, o)).slice(0, 6)
	for t in victims:
		if not saving_throw(t, "wis", ctx.dc, c, {"spell": true}):
			add_effect(t, {"name": "Slowed", "src": c.id, "spell": sp.id, "conc": true, "mods": {"ac": -2, "speed_mult": 0.5, "no_reactions": true}, "save_ends": {"ability": "wis", "dc": ctx.dc}, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_banishment(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if not saving_throw(t, "cha", ctx.dc, c, {"spell": true}):
			add_effect(t, {"name": "Banished", "cond": "banished", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id})
			log_line("  %s vanishes to another plane!" % nm(t))
	return true

## Rope Trick (PHB): a rope rises from the caster's cell to an invisible entrance that stays open
## for the hour the spell lasts (it outlasts the fight). How it plays here:
## - The caster's side climbs in from within 5 ft of the rope: 10 ft of movement (5 ft of rope at
##   climbing cost), or 5 ft for a creature with a climbing or flying speed. Leaving a foe's reach
##   that way provokes opportunity attacks. Up to eight creatures, Medium or smaller, fit.
## - Leaving is a drop to the ground under the rope and costs no movement.
## - Attacks and spells can't cross the entrance either way, and nothing outside can see in, so
##   those inside can't be seen, targeted or caught in areas, and have to drop out to attack or
##   cast at the world. Those inside pull the rope up after them, so foes can't follow.
## - Everything inside drops out when the spell ends. A caster keeps one rope at a time.
const ROPE_CAPACITY := 8
## A cell far off the map: "from" or "to" for a move that starts or ends in a Rope Trick space.
const NOWHERE := Vector2i(-9999, -9999)

func _sp_rope_trick(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	end_rope(c.id)
	ropes().append({"id": new_id("r"), "src": c.id, "team": c.team, "pos": c.pos, "rounds": int(sp.get("duration_rounds", 600)), "name": sp.name})
	log_line("  A rope rises to an invisible extradimensional space. The way in stays open: allies within 5 ft can climb up, and drop back out.")
	return true

## Feet of movement it costs `c` to go up the rope.
func rope_climb_cost(c: Dictionary) -> int:
	var easy: bool = ((int(c.get("climb", 0)) > 0 or int(c.get("fly", 0)) > 0) and c.form.is_empty()) or mod_sum(c, "fly") > 0 or stormborn_flies(c)
	return (5 if easy and not mod_any(c, "no_fly") else 10) + (5 if _crawling(c) else 0)

## The nearest open Rope Trick that would let `c` in (one cast by its own side), or {}.
func rope_for(c: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	for r in ropes():
		if str(r.get("team", "")) != str(c.get("team", "")):
			continue
		if best.is_empty() or dist_to_cell(c, r.pos) < dist_to_cell(c, best.pos):
			best = r
	return best

## Why `c` can't climb rope `r` right now ("" if it can).
func rope_block_reason(c: Dictionary, r: Dictionary) -> String:
	if r.is_empty():
		return "No rope to climb"
	if dist_to_cell(c, r.pos) > 5:
		return "Move within 5 ft of the rope first"
	if size_rank(c) > SIZE_RANK.medium:
		return "Too big for the space"
	if rope_occupants(str(r.src)).size() >= ROPE_CAPACITY:
		return "The space is full (%d creatures)" % ROPE_CAPACITY
	if s.in_combat and move_budget(c) < rope_climb_cost(c):
		return "Not enough movement (needs %d ft)" % rope_climb_cost(c) if eff_speed(c) > 0 else "Your speed is 0"
	return ""

## `c` climbs rope `r` into the space above it. Returns false if it couldn't (or was stopped on the way).
func enter_rope(c: Dictionary, r: Dictionary) -> bool:
	if in_rope(c) or rope_block_reason(c, r) != "":
		return false
	var from: Vector2i = c.pos
	if s.in_combat:
		if has_cond(c, "prone") and c.hp > 0 and can_stand(c):
			stand_up(c)
		# Going up the rope takes the creature out of every reach around it.
		_opportunity_attacks(c, from, NOWHERE)
		var cost: int = rope_climb_cost(c)
		if not alive(c) or c.hp <= 0 or move_left(c) < cost:
			sync_move(c)
			return false
		c.turn.moved = int(c.turn.get("moved", 0)) + cost
	c.pos = r.pos
	c.hidden = false
	add_effect(c, {"name": "Rope Trick", "tag": "rope_trick", "src": str(r.src), "spell": "rope_trick", "rounds": 9999, "tick_cid": "none"})
	events.append({"t": "move", "cid": c.id, "path": [from, r.pos]})
	log_line("%s climbs the rope into the Rope Trick space." % nm(c))
	release_broken_grapples()
	sync_move(c)
	return true

## Where `c` lands when it leaves its Rope Trick space: under the rope, or the nearest free spot.
func rope_landing(c: Dictionary) -> Vector2i:
	var r: Dictionary = rope_of(rope_space(c))
	var under: Vector2i = r.pos if not r.is_empty() else c.pos
	var spot: Vector2i = _free_spot_near(under, int(sqrt(occupied_cells(c).size())))
	return spot if spot.x >= 0 else under

## `c` drops out of its Rope Trick space to the ground. Returns false if it wasn't in one.
func exit_rope(c: Dictionary, quiet := false) -> bool:
	if not in_rope(c):
		return false
	var land: Vector2i = rope_landing(c)
	remove_effects_where(c, func(e): return e.get("tag", "") == "rope_trick")
	c.pos = land
	events.append({"t": "move", "cid": c.id, "path": [land]})
	if not quiet:
		log_line("%s drops down out of the Rope Trick space." % nm(c))
	# Whatever fills the landing spot (Moonbeam, Spirit Guardians...) catches it as it arrives.
	if s.in_combat and alive(c):
		_zone_enter(c, NOWHERE, land)
	sync_move(c)
	return true

## The Rope Trick cast by `src_id` ends: everything inside drops out.
func end_rope(src_id: String) -> void:
	var r: Dictionary = rope_of(src_id)
	if r.is_empty():
		return
	log_line("%s's Rope Trick ends." % nm(C(src_id)) if not C(src_id).is_empty() else "A Rope Trick ends.")
	for o in rope_occupants(src_id):
		exit_rope(o, true)
		log_line("  %s drops out of the vanishing space." % nm(o))
	ropes().erase(r)

## Count down the Rope Trick `cid` cast (on its turns, like its zones).
func _tick_ropes(cid: String) -> void:
	var r: Dictionary = rope_of(cid)
	if r.is_empty():
		return
	r.rounds = int(r.get("rounds", 1)) - 1
	if int(r.rounds) <= 0:
		end_rope(cid)

func _sp_hold_person(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if sp.id == "hold_person" and t.type != "humanoid":
			log_line("  %s is not humanoid and is unaffected." % nm(t))
			continue
		if not saving_throw(t, "wis", ctx.dc, c, {"spell": true, "heightened": ctx.meta == "heightened"}):
			add_effect(t, {"name": "Held", "cond": "paralyzed", "src": c.id, "spell": sp.id, "conc": true, "save_ends": {"ability": "wis", "dc": ctx.dc}, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_hold_monster(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return _sp_hold_person(c, sp, cbd, targets, ctx)

func _sp_polymorph(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if hostile(c, t):
			if t.kind == "summon" or saving_throw(t, "wis", ctx.dc, c, {"spell": true}):
				continue
			var form = CombatantFactory.wild_shape_form("cat" if Data.monsters.has("cat") else "giant_rat")
			t.form = form
			add_effect(t, {"name": "Polymorphed", "tag": "wild_shape", "form_effect": true, "src": c.id, "spell": sp.id, "conc": true, "rounds": 600, "tick_cid": c.id})
			log_line("  %s is turned into a %s!" % [nm(t), form.name])
		else:
			var best = ""
			var best_cr = -1.0
			for m in Data.monsters.values():
				if m.get("type", "") == "beast" and float(m.cr) <= float(t.level) and float(m.cr) > best_cr:
					best_cr = float(m.cr)
					best = m.id
			if best != "":
				t.form = CombatantFactory.wild_shape_form(best)
				add_effect(t, {"name": "Polymorphed", "tag": "wild_shape", "form_effect": true, "src": c.id, "spell": sp.id, "conc": true, "rounds": 600, "tick_cid": c.id})
				log_line("  %s becomes a %s!" % [nm(t), t.form.name])
	return true

func _sp_power_word_kill(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if t.hp <= 100:
			apply_damage(t, [{"amount": t.hp + t.temp_hp + (t.max_hp if t.kind == "pc" else 0), "type": "psychic"}], c, {"spell": true})
		else:
			log_line("  %s has too much vitality (%d HP)." % [nm(t), t.hp])
	return true

func _sp_power_word_stun(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if t.hp <= 150:
			add_effect(t, {"name": "Stunned", "cond": "stunned", "src": c.id, "spell": sp.id, "save_ends": {"ability": "con", "dc": ctx.dc}, "rounds": 100, "tick_cid": c.id})
	return true

## Command: the caster picks the word (opts.command: approach, drop, flee, grovel or halt). Each target
## that fails its WIS save obeys on its next turn (see _obey_command). Undead are unaffected.
func _sp_command(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var word: String = str(ctx.opts.get("command", ""))
	if not word in COMMAND_WORDS:
		word = command_word_for(c, targets[0] if not targets.is_empty() else {})
	log_line("  \"%s!\"" % word.capitalize())
	for t in targets:
		if not alive(t):
			continue
		fx("bolt", c.pos, t.pos, "#c8a0ff", [], "psychic")
		if str(t.get("type", "")) == "undead":
			log_line("  %s is undead and ignores the command." % nm(t))
			continue
		if saving_throw(t, "wis", int(ctx.dc), c, {"spell": true, "heightened": ctx.meta == "heightened" and t == targets[0]}):
			continue
		add_effect(t, {"name": "Commanded (%s)" % word.capitalize(), "tag": "commanded", "command": word, "src": c.id,
			"spell": "command", "rounds": 1, "tick_cid": t.id, "tick_on": "end"})
		log_line("  %s must %s on its next turn." % [nm(t), word])
	return true

## The word the AI (or a caster who didn't pick one) gives: grovel when an ally of the caster is
## next to the target to take advantage of it lying prone, otherwise halt.
func command_word_for(c: Dictionary, t: Dictionary) -> String:
	if not t.is_empty():
		for o in allies_of(c):
			if conscious(o) and dist(o, t) <= 5:
				return "grovel"
	return "halt"

func _sp_revivify(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if revivable(t):
			t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			t.hp = 1
			log_line("  %s returns to life!" % nm(t))
	return true

func _sp_spare_the_dying(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if t.hp <= 0 and not t.death.dead:
			make_stable(t)
			log_line("  %s is stabilized." % nm(t))
	return true

func _sp_ray_of_frost(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var e: Dictionary = cbd.duplicate(true)
	e.effect = {"name": "Chilled", "mods": {"speed": -10}, "duration_rounds": 1}
	_generic_spell(c, sp, e, targets, ctx)
	return true

func _sp_chill_touch(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var e: Dictionary = cbd.duplicate(true)
	e.effect = {"name": "Chill Touch", "mods": {"no_heal": true}, "duration_rounds": 1}
	_generic_spell(c, sp, e, targets, ctx)
	return true

func _sp_shocking_grasp(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var e: Dictionary = cbd.duplicate(true)
	e.effect = {"name": "Shocked", "mods": {"no_reactions": true}, "duration_rounds": 1}
	_generic_spell(c, sp, e, targets, ctx)
	return true

func _sp_true_strike(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		# Advantage on your first attack against it on your NEXT turn: survives the end of this turn.
		add_effect(t, {"name": "True Strike", "tag": "true_strike", "src": c.id, "spell": sp.id, "conc": true, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
	return true

func _sp_resistance(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		add_effect(t, {"name": "Resistance", "src": c.id, "spell": sp.id, "conc": true, "one_save": true, "mods": {"save_dice": "1d4"}, "rounds": 10, "tick_cid": c.id})
	return true

## Guidance (PHB 2014): +1d4 to one ability check before the spell ends. Initiative is a Dexterity check
## (PHB p.177/189), so it counts, as do the checks the engine rolls itself (grapple, shove, escape, Stealth...).
func _sp_guidance(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in (targets if not targets.is_empty() else [c]):
		add_effect(t, {"name": "Guidance", "tag": "guidance", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id})
	return true

## Guidance on an ability check `c` has just rolled (initiative): a player is asked, an automatic user always
## adds it. Returns the 1d4 (0 without Guidance or when the player says no).
func guidance_bonus(c: Dictionary, ctx := "") -> int:
	if not has_tag(c, "guidance"):
		return 0
	if not fix_use(c, "guidance", true, (ctx if ctx != "" else "%s is making an ability check." % c.name) + " Add Guidance (+1d4)? The cantrip ends."):
		return 0
	return _spend_guidance(c)

## Would `c`'s player be asked about adding Guidance to a roll just made? (A player's character set to ask,
## with Guidance on it; see init_defer.)
func guidance_offer(c: Dictionary) -> bool:
	return has_tag(c, "guidance") and c.get("kind", "") == "pc" and not c.get("ai", false) and conscious(c) \
		and fix_mode(c, "guidance") == "ask"

## Raise `c`'s initiative by `add` after the order is set (Guidance said yes to after the roll) and move it, with
## the summons that act right after it, to its new place. While the first turn is held (s.init_hold) the top of
## the order is whoever comes first now; in a fight under way the creature whose turn it is keeps it.
func raise_initiative(c: Dictionary, add: int) -> void:
	var hold: bool = s.get("init_hold", false)
	var cur_id: String = "" if hold else str(current().get("id", ""))
	var follows := func(o: Dictionary) -> bool:
		return o.get("kind", "") == "summon" and not o.get("own_init", false)
	c.init = int(c.get("init", 0)) + add
	var block: Array = [str(c.id)]
	for id in s.order:
		var o: Dictionary = C(str(id))
		if follows.call(o) and str(o.get("summoner", "")) == str(c.id):
			o.init = c.init
			block.append(str(id))
	var order: Array = (s.order as Array).filter(func(id): return not str(id) in block)
	var at: int = order.size()
	var key := [int(c.init), int(c.get("init_tiebreak", 0))]
	for i in order.size():
		var o: Dictionary = C(str(order[i]))
		if follows.call(o):
			continue
		if [int(o.get("init", 0)), int(o.get("init_tiebreak", 0))] < key:
			at = i
			break
	for j in block.size():
		order.insert(at + j, block[j])
	s.order = order
	s.turn = 0 if hold else maxi(0, order.find(cur_id))

## Ends Guidance on `c` and returns its 1d4 (0 without it).
func _spend_guidance(c: Dictionary) -> int:
	var g: Dictionary = {}
	for e in c.get("effects", []):
		if e.get("tag", "") == "guidance":
			g = e
			break
	if g.is_empty():
		return 0
	var r: int = Dice.d(4)
	log_line("  Guidance: +%d" % r)
	var caster = s.combatants.get(str(g.get("src", "")))
	if caster != null and str(caster.get("conc", {}).get("spell", "")) == "guidance":
		end_concentration(caster, true)
	remove_effects_where(c, func(e): return e.get("tag", "") == "guidance")
	return r

func _sp_blade_ward(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	add_effect(c, {"name": "Blade Ward", "src": c.id, "mods": {"resist": ["bludgeoning", "piercing", "slashing"]}, "rounds": 1, "tick_cid": c.id})
	return true

func _sp_shillelagh(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	add_effect(c, {"name": "Shillelagh", "tag": "shillelagh", "src": c.id, "rounds": 10, "tick_cid": c.id})
	return true

func _sp_faerie_fire(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return false

func _sp_healing_word_mass(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	return false

## Dispel Magic: spells on the target of the slot's level or lower end; each stronger one needs a
## spellcasting ability check against DC 10 + its level. On an ally only spells from hostile casters
## are dispelled (the caster picks which magic to end); on anyone else, every spell on it.
func _sp_dispel_magic(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var auto_lv: int = int(ctx.slot)
	for t in targets:
		var ended = 0
		var friendly: bool = not hostile(c, t)
		for e in t.effects.duplicate():
			var sid: String = str(e.get("spell", ""))
			if sid == "" or not e in t.effects:
				continue
			var esp = Data.spell(sid)
			if esp.is_empty() or int(esp.get("level", 0)) <= 0:
				continue
			var esrc = C(str(e.get("src", "")))
			if friendly and (esrc.is_empty() or not hostile(c, esrc)):
				continue
			var lv: int = int(esp.level) + int(e.get("upl", 0))
			if lv > auto_lv:
				var bonus: int = int(ctx.entry.get("mod", 0)) + (int(c.prof) if c.features.has("improved_abjuration") else 0)
				var roll: int = int(Dice.roll_d20(0, c.tags.has("halfling_lucky")).roll) + bonus
				if roll < 10 + lv:
					log_line("  %s holds against the dispel (check %d vs DC %d)." % [esp.name, roll, 10 + lv])
					continue
				log_line("  Check %d vs DC %d: %s unravels." % [roll, 10 + lv, esp.name])
			t.effects.erase(e)
			ended += 1
			log_line("  %s on %s is dispelled." % [e.get("name", esp.name), nm(t)])
			if e.get("form_effect", false):
				end_wild_shape(t)
			# A concentration spell with nothing left of it ends for its caster.
			if e.get("conc", false) and not esrc.is_empty() and esrc.conc.get("spell", "") == sid and not _spell_still_active(esrc.id, sid):
				end_concentration(esrc, true)
		if ended == 0:
			log_line("  No spell on %s is dispelled." % nm(t))
		refresh_teams()
		sync_move(t)
	return true

## Whether anything of `sid` cast by `src_id` is still on a creature or in a zone.
func _spell_still_active(src_id: String, sid: String) -> bool:
	for o in all_combatants():
		for e in o.effects:
			if e.get("src", "") == src_id and e.get("spell", "") == sid:
				return true
	for z in s.zones:
		if z.get("src", "") == src_id and z.get("spell", "") == sid:
			return true
	return false

## Lesser Restoration: end one disease or the blinded, deafened, paralyzed or poisoned condition.
func _sp_lesser_restoration(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		# A disease (Contagion) goes first: all of it.
		var sick: Array = t.effects.filter(func(e): return e.get("disease", false))
		if not sick.is_empty():
			var d0: Dictionary = sick[0]
			remove_effects_where(t, func(e): return e.get("disease", false) and str(e.get("spell", "")) == str(d0.get("spell", "")) and str(e.get("src", "")) == str(d0.get("src", "")))
			log_line("  %s is cured of the disease." % nm(t))
			continue
		for cond in ["paralyzed", "blinded", "poisoned", "deafened"]:
			var hit: Array = t.effects.filter(func(e): return e.get("cond", "") == cond)
			if not hit.is_empty():
				remove_effect(t, hit[0].eid)
				log_line("  %s is no longer %s." % [nm(t), cond])
				break
	return true

## Life Transference: the caster takes 4d8 necrotic (+1d8 per slot above 3rd, can't be reduced)
## and the target regains twice that.
func _sp_life_transference(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var t: Dictionary = targets[0] if not targets.is_empty() else {}
	if t.is_empty() or t.id == c.id:
		log_line("  Life Transference needs another creature to heal.")
		return true
	var cost: int = Dice.roll(Dice.add("4d8", Dice.times("1d8", ctx.upl))).total
	var before: int = int(c.hp)
	c.hp = int(c.hp) - cost
	log_line("  %s pours %d HP of their own life force out." % [nm(c), cost])
	float_text(c.id, "-%d" % cost, "#8a4ac0")
	if c.hp <= 0:
		_on_zero(c, {}, -c.hp, {}, before > 0)
	heal_creature(t, cost * 2, c, sp.name)
	fx("burst", t.pos, t.pos, "#7fdc7f")
	return true

## Divine Word: each chosen creature within 30 ft makes a CHA save; on a failure what happens depends
## on its current HP: 50 or fewer deafened (1 minute), 40 or fewer also blinded (10 minutes),
## 30 or fewer also stunned (1 hour), 20 or fewer killed.
func _sp_divine_word(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in _spell_targets_area(c, sp, cbd, ctx):
		if not alive(t) or t.hp <= 0 or saving_throw(t, "cha", ctx.dc, c, {"spell": true}):
			continue
		var hp: int = int(t.hp)
		if hp > 50:
			log_line("  %s is too hale to be affected." % nm(t))
			continue
		if hp <= 20:
			log_line("  The word slays %s outright!" % nm(t))
			apply_damage(t, [{"amount": hp + int(t.temp_hp) + int(t.max_hp), "type": "radiant"}], c, {"spell": true})
			continue
		var rounds: int = 600 if hp <= 30 else (100 if hp <= 40 else 10)
		add_effect(t, {"name": "Deafened", "cond": "deafened", "src": c.id, "spell": sp.id, "rounds": rounds, "tick_cid": c.id})
		if hp <= 40:
			add_effect(t, {"name": "Blinded", "cond": "blinded", "src": c.id, "spell": sp.id, "rounds": rounds, "tick_cid": c.id})
		if hp <= 30:
			add_effect(t, {"name": "Stunned", "cond": "stunned", "src": c.id, "spell": sp.id, "rounds": rounds, "tick_cid": c.id})
	return true

## Power Word Pain: a creature with 100 HP or fewer is wracked (speed 10 ft at most, disadvantage on
## attacks and on saves other than CON) until it succeeds on a CON save at the end of one of its turns.
func _sp_power_word_pain(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if int(t.hp) > 100:
			log_line("  %s has too much life left to be affected." % nm(t))
			continue
		if "charmed" in t.cond_immune:
			log_line("  %s is unaffected." % nm(t))
			continue
		add_effect(t, {"name": "Wracked", "src": c.id, "spell": sp.id, "rounds": 600, "tick_cid": c.id,
			"mods": {"max_speed": 10, "disadvantage_attack": true, "save_dis": ["str", "dex", "int", "wis", "cha"]},
			"save_ends": {"ability": "con", "dc": ctx.dc}})
		log_line("  %s is wracked with pain." % nm(t))
	return true

const CHAOS_TYPES := ["acid", "cold", "fire", "force", "lightning", "poison", "psychic", "thunder"]

## Chaos Bolt: 2d8 + 1d6 (+1d6 per slot level), the type set by one of the d8s; if both d8s match,
## the bolt leaps to another creature within 30 ft of the one it hit.
func _sp_chaos_bolt(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var t: Dictionary = targets[0] if not targets.is_empty() else {}
	var hit_ids: Array = []
	while not t.is_empty() and alive(t):
		hit_ids.append(t.id)
		fx("bolt", c.pos, t.pos, "#d070ff", [], "force")
		var r = roll_attack(c, t, {"to_hit": ctx.attack, "melee": false, "range": int(sp.range)}, {"melee": false, "spell": true})
		t = r.get("target", t)
		if not r.hit:
			break
		var a: int = Dice.d(8)
		var b: int = Dice.d(8)
		var typ: String = CHAOS_TYPES[a - 1]
		var extra: String = Dice.add("1d6", Dice.times("1d6", int(ctx.upl)))
		var amt: int = a + b + Dice.roll(extra, {"crit": r.crit}).total
		if r.crit:
			amt += Dice.roll("2d8").total
		log_line("  The bolt turns to %s (d8s: %d, %d)." % [typ, a, b])
		apply_damage(t, [{"amount": amt, "type": typ}], c, {"spell": true, "attack": true})
		if a != b:
			break
		var nxt: Dictionary = {}
		for o in enemies_of(c):
			if not o.id in hit_ids and o.hp > 0 and dist(o, t) <= 30:
				nxt = o
				break
		if nxt.is_empty():
			break
		log_line("  The chaos leaps to %s!" % nm(nxt))
		t = nxt
	return true

## Lightning Lure: STR save or the target (Large or smaller) is pulled up to 10 ft toward the caster,
## then takes the lightning only if it ends within 5 ft.
func _sp_lightning_lure(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var parts = _spell_damage(c, sp, cbd, ctx)
	for t in targets:
		if saving_throw(t, "str", ctx.dc, c, {"spell": true}):
			continue
		if size_rank(t) <= 3:
			pull_creature(t, center_of(c), 10)
		if dist(c, t) <= 5 and alive(t):
			apply_damage(t, _roll_parts(c, parts, false, ctx), c, {"spell": true})
		else:
			log_line("  %s ends too far away to be shocked." % nm(t))
	return true

## Negative Energy Flood: undead gain 5d12 temporary HP instead; others make a CON save, half on success.
func _sp_negative_energy_flood(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if str(t.get("type", "")) == "undead":
			grant_temp_hp(t, Dice.roll("5d12").total, sp.name)
			continue
		var ok = saving_throw(t, "con", ctx.dc, c, {"spell": true})
		var amt: int = Dice.roll("5d12").total
		apply_damage(t, [{"amount": amt / 2 if ok else amt, "type": _book_type(c, ctx, "necrotic")}], c, {"spell": true, "spell_level": ctx.slot})
	return true

## Enlarge/Reduce: allies are enlarged (+1d4 weapon damage, advantage on STR saves) unless the caster
## picks "reduce" (opts.mode); a hostile target is reduced (-1d4 weapon damage, disadvantage on STR
## saves) on a failed CON save.
func _sp_enlarge_reduce(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		var reduce: bool = hostile(c, t) or str(ctx.opts.get("mode", "")) == "reduce"
		if hostile(c, t) and saving_throw(t, "con", ctx.dc, c, {"spell": true}):
			continue
		if reduce:
			add_effect(t, {"name": "Reduced", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id,
				"mods": {"weapon_damage_penalty": "1d4", "save_dis": ["str"]}})
			log_line("  %s shrinks." % nm(t))
		else:
			add_effect(t, {"name": "Enlarged", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id,
				"mods": {"extra_damage": {"dice": "1d4", "type": "bludgeoning"}, "save_adv": ["str"]}})
			log_line("  %s grows." % nm(t))
	return true

## Vortex Warp: a target that fails its CON save (allies may choose to fail) is teleported to the chosen
## point, or if none was picked, as far from the caster as the spell reaches.
func _sp_vortex_warp(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var rng: int = 90 + 30 * int(ctx.upl)
	for t in targets:
		if hostile(c, t) and saving_throw(t, "con", ctx.dc, c, {"spell": true}):
			continue
		var dest: Vector2i = ctx.cell
		if dest == c.pos or dist_to_cell(c, dest) > rng or not los_cells(c.pos, dest):
			var best_d = -1
			for x in range(c.pos.x - rng / 5, c.pos.x + rng / 5 + 1):
				for y in range(c.pos.y - rng / 5, c.pos.y + rng / 5 + 1):
					var q = Vector2i(x, y)
					if not in_bounds(q) or blocks_move(q) or not creature_at(q).is_empty() or not los_cells(c.pos, q):
						continue
					var d: int = cheb(q, c.pos) if hostile(c, t) else -cheb(q, c.pos)
					if d > best_d or best_d == -1:
						best_d = d
						dest = q
		if teleport(t, dest):
			log_line("  %s is swept away through a vortex." % nm(t))
	return true

## Calm Emotions: allies in the area are freed of charm and fear; hostile humanoids that fail a CHA save
## become indifferent and won't harm the caster's side until the spell ends or they're hurt.
func _sp_calm_emotions(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in _spell_targets_area(c, sp, cbd, ctx):
		if not hostile(c, t):
			remove_effects_where(t, func(e): return e.get("cond", "") in ["charmed", "frightened"])
			log_line("  %s is calmed." % nm(t))
			continue
		if str(t.get("type", "")) != "humanoid" and t.get("kind", "") != "pc":
			continue
		if saving_throw(t, "cha", ctx.dc, c, {"spell": true, "cond": "charmed"}):
			continue
		add_effect(t, {"name": "Calmed", "tag": "pacified", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id, "end_on_damage": true})
		log_line("  %s loses the will to fight." % nm(t))
	return true

## Reality Break: on a failed WIS save the target suffers a random tear in reality now and at the end
## of each of its turns until it succeeds on the save (see _reality_tear).
func _sp_reality_break(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in targets:
		if saving_throw(t, "wis", ctx.dc, c, {"spell": true}):
			continue
		add_effect(t, {"name": "Reality Break", "tag": "reality_break", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id, "dc": ctx.dc})
		_reality_tear(c, t)
	return true

## d10: 1-2 stunned until the end of its next turn; 3-5 6d12 psychic; 6-8 8d12 force and teleported up
## to 30 ft at random; 9-10 10d12 cold and blinded until the end of its next turn.
func _reality_tear(c: Dictionary, t: Dictionary) -> void:
	var r: int = Dice.d(10)
	if r <= 2:
		log_line("  Reality warps around %s, leaving it stunned (%d)." % [nm(t), r])
		add_effect(t, {"name": "Reality-stunned", "cond": "stunned", "src": c.id, "spell": "reality_break", "rounds": 1, "tick_cid": t.id, "tick_on": "end"})
	elif r <= 5:
		log_line("  Visions of the void claw at %s's mind (%d)." % [nm(t), r])
		apply_damage(t, [{"amount": Dice.roll("6d12").total, "type": "psychic"}], c, {"spell": true})
	elif r <= 8:
		log_line("  A rift swallows %s and spits it out elsewhere (%d)." % [nm(t), r])
		apply_damage(t, [{"amount": Dice.roll("8d12").total, "type": "force"}], c, {"spell": true})
		if alive(t):
			var spot := _free_spot_near(t.pos + Vector2i(randi_range(-6, 6), randi_range(-6, 6)), int(t.sz))
			if spot.x >= 0:
				teleport(t, spot)
	else:
		log_line("  The cold of the void engulfs %s (%d)." % [nm(t), r])
		apply_damage(t, [{"amount": Dice.roll("10d12").total, "type": "cold"}], c, {"spell": true})
		if alive(t):
			add_effect(t, {"name": "Void-blinded", "cond": "blinded", "src": c.id, "spell": "reality_break", "rounds": 1, "tick_cid": t.id, "tick_on": "end"})

const PRISM := [["fire", "red"], ["acid", "orange"], ["lightning", "yellow"], ["poison", "green"], ["cold", "blue"]]

## Prismatic Spray: each creature in the cone makes one DEX save and is struck by a random ray (d8):
## 1-5 10d6 of an element (half on a save); 6 indigo: restrained, turning to stone after three failed
## CON saves; 7 violet: blinded, repeating a WIS save; 8: struck by two rays (rerolling 8s).
func _sp_prismatic_spray(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	for t in _spell_targets_area(c, sp, cbd, ctx):
		if not alive(t):
			continue
		var ok = saving_throw(t, "dex", ctx.dc, c, {"spell": true})
		var rays: Array = [Dice.d(8)]
		if rays[0] == 8:
			rays = [Dice.d(7), Dice.d(7)]
		for r in rays:
			if r <= 5:
				var amt: int = Dice.roll("10d6").total
				log_line("  A %s ray strikes %s." % [PRISM[r - 1][1], nm(t)])
				apply_damage(t, [{"amount": amt / 2 if ok else amt, "type": PRISM[r - 1][0]}], c, {"spell": true})
			elif ok:
				log_line("  %s dodges the %s ray." % [nm(t), "indigo" if r == 6 else "violet"])
			elif r == 6:
				log_line("  An indigo ray begins to turn %s to stone." % nm(t))
				add_effect(t, {"name": "Indigo Ray", "cond": "restrained", "src": c.id, "spell": sp.id, "rounds": 9999, "tick_cid": "none", "dc": ctx.dc,
					"save_count": {"ability": "con", "fails": 3, "successes": 3, "on_fail": {"name": "Petrified", "condition": "petrified", "duration_rounds": 0}}})
			else:
				log_line("  A violet ray blinds %s." % nm(t))
				add_effect(t, {"name": "Violet Ray", "cond": "blinded", "src": c.id, "spell": sp.id, "rounds": 10, "tick_cid": c.id, "save_ends": {"ability": "wis", "dc": ctx.dc}})
	return true

## Mass Heal: 700 HP of healing shared among the chosen creatures, most hurt first; it also cures
## blindness and deafness.
func _sp_mass_heal(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var pool: int = 700
	var healed_other := false
	var order: Array = targets.filter(func(o): return alive(o) and not hostile(c, o))
	order.sort_custom(func(a, b): return float(maxi(0, a.hp)) / a.max_hp < float(maxi(0, b.hp)) / b.max_hp)
	for t in order:
		remove_effects_where(t, func(e): return e.get("cond", "") in ["blinded", "deafened"])
		var need: int = int(t.max_hp) - maxi(0, int(t.hp))
		if need <= 0 or pool <= 0:
			continue
		var amt: int = mini(need, pool)
		pool -= amt
		if heal_creature(t, amt, c, sp.name) > 0 and t.id != c.id:
			healed_other = true
	if healed_other:
		blessed_healer(c, int(ctx.slot))
	return true

## Eyebite: one creature within 60 ft makes a WIS save or suffers the caster's choice (opts.eyebite):
## asleep (unconscious until it takes damage, the default), panicked (frightened and running from the
## caster each turn) or sickened (disadvantage on attacks, repeating the save each turn).
func _sp_eyebite(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var mode: String = str(ctx.opts.get("eyebite", "asleep"))
	for t in targets:
		if not alive(t) or saving_throw(t, "wis", ctx.dc, c, {"spell": true}):
			continue
		match mode:
			"panicked":
				add_effect(t, {"name": "Panicked", "cond": "frightened", "tag": "compelled", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id})
			"sickened":
				add_effect(t, {"name": "Sickened", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id, "mods": {"disadvantage_attack": true}, "save_ends": {"ability": "wis", "dc": ctx.dc}})
			_:
				if "charmed" in t.cond_immune or str(t.get("type", "")) in ["undead", "construct"]:
					log_line("  %s can't be put to sleep." % nm(t))
					continue
				add_effect(t, {"name": "Eyebitten", "cond": "unconscious", "src": c.id, "spell": sp.id, "conc": true, "rounds": 10, "tick_cid": c.id, "end_on_damage": true})
		log_line("  %s is %s." % [nm(t), mode])
	return true

## Summon Beast: a bestial spirit appears at the point, joins the fight right after the caster and lasts
## while the caster concentrates (opts.beast: air, land or water; land by default).
func _sp_summon_beast(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var kind: String = str(ctx.opts.get("beast", "land"))
	var o = CombatantFactory.bestial_spirit(new_id("s"), c, kind, int(ctx.slot), int(ctx.attack))
	var spot := _free_spot_near(ctx.cell, 1)
	if spot.x < 0:
		log_line("  There's no room for the spirit.")
		end_concentration(c, true)
		return true
	o.pos = spot
	o.conc_summon = c.id + ":" + sp.id
	o.init = int(c.get("init", 0))
	s.combatants[o.id] = o
	_durable_summons(c, sp, [o])
	_join_after_caster(c, [o])
	add_effect(c, {"name": sp.name, "tag": "summon_beast", "src": c.id, "spell": sp.id, "conc": true, "rounds": int(sp.get("duration_rounds", 600)), "tick_cid": c.id})
	fx("burst", spot, spot, "#8fd07a", [], "buff")
	log_line("  A %s spirit takes shape." % kind)
	return true

## Conjure Animals, Woodland Beings, Minor Elementals (combat.conjure.tiers): one creature of CR 2, two of CR 1,
## four of CR 1/2 or eight of CR 1/4 or lower, times combat.conjure.mult at higher slots. Conjure Elemental, Fey,
## Celestial: one creature up to max_cr (+ cr_per_slot per slot level above the spell's; Celestial: cr_at_9).
## The caster picks the creature (PHB wording); they act right after the caster and last while it concentrates.
func conjure_count(cj: Dictionary, cr: float, slot: int) -> int:
	if not cj.get("tiers", false):
		return 1
	var n := 1 if cr >= 2.0 else (2 if cr >= 1.0 else (4 if cr >= 0.5 else 8))
	var mult := 1
	for k in cj.get("mult", {}):
		if slot >= int(k):
			mult = maxi(mult, int(cj.mult[k]))
	return n * mult

func conjure_max_cr(cj: Dictionary, base: int, slot: int) -> float:
	if cj.get("tiers", false):
		return 2.0
	if slot >= 9 and cj.has("cr_at_9"):
		return float(cj.cr_at_9)
	return float(cj.get("max_cr", 1)) + float(cj.get("cr_per_slot", 0)) * maxi(0, slot - base)

## The creatures `c` could conjure with `sp` (at its highest free slot): [[monster id, label], ...].
func conjure_options(sp: Dictionary, cj: Dictionary, c: Dictionary) -> Array:
	var top := int(sp.get("level", 1))
	for L in range(int(sp.get("level", 1)), 10):
		if slots_free(c, L) > 0:
			top = L
	var mx := conjure_max_cr(cj, int(sp.get("level", 1)), top)
	var out: Array = []
	for m in Data.monsters_sorted():
		if str(m.get("type", "")) in cj.get("type", []) and float(m.get("cr", 0)) <= mx:
			var n := conjure_count(cj, float(m.cr), int(sp.get("level", 1)))
			out.append([str(m.id), "%s (CR %s)%s" % [str(m.name), Data.cr_text(m.cr), (" ×%d" % n) if n > 1 else ""]])
	return out

func _sp_conjure(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var cj: Dictionary = cbd.get("conjure", {})
	var mid := str(ctx.opts.get("form", ""))
	var m: Dictionary = Data.monster(mid)
	if m.is_empty() or not str(m.get("type", "")) in cj.get("type", []):
		log_line("  Nothing answers the call.")
		end_concentration(c, true)
		return true
	if float(m.get("cr", 0)) > conjure_max_cr(cj, int(sp.level), int(ctx.slot)):
		log_line("  A %s is too mighty for that slot." % str(m.name).to_lower())
		end_concentration(c, true)
		return true
	var made: Array = []
	for i in conjure_count(cj, float(m.cr), int(ctx.slot)):
		var o: Dictionary = summon_creature(c, mid, ctx.cell, {"spirit": "fey" if str(m.type) == "beast" and sp.id == "conjure_animals" else ""})
		if o.is_empty():
			break
		o.conc_summon = c.id + ":" + sp.id
		made.append(o)
	if made.is_empty():
		log_line("  There's no room there.")
		end_concentration(c, true)
		return true
	_durable_summons(c, sp, made)
	enter_initiative(c, made)
	add_effect(c, {"name": sp.name, "tag": "summon_conc", "src": c.id, "spell": sp.id, "conc": true, "rounds": maxi(1, int(sp.get("duration_rounds", 600))), "tick_cid": c.id})
	fx("burst", made[0].pos, made[0].pos, "#8fd07a", [], "buff")
	log_line("  %d %s answer%s the call." % [made.size(), str(m.name).to_lower() + ("s" if made.size() > 1 else ""), "" if made.size() > 1 else "s"])
	return true

## Tasha's summoning spells (Summon Aberration, Celestial, Construct, Elemental, Fey, Fiend, Shadowspawn, Undead,
## Draconic Spirit): a spirit of the chosen kind (opts.kind) appears at the point with numbers from the slot level
## (CombatantFactory.tasha_spirit), acts right after the caster and lasts while the caster concentrates.
func _sp_tasha_spirit(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var o: Dictionary = CombatantFactory.tasha_spirit(new_id("s"), c, str(sp.id), str(ctx.opts.get("kind", "")), int(ctx.slot), int(ctx.attack), int(ctx.dc))
	if o.is_empty():
		return false
	var spot := _free_spot_near(ctx.cell, int(o.sz))
	if spot.x < 0:
		log_line("  There's no room for the spirit.")
		end_concentration(c, true)
		return true
	o.pos = spot
	o.conc_summon = c.id + ":" + sp.id
	o.init = int(c.get("init", 0))
	s.combatants[o.id] = o
	_durable_summons(c, sp, [o])
	_join_after_caster(c, [o])
	add_effect(c, {"name": sp.name, "tag": "summon_spirit", "src": c.id, "spell": sp.id, "conc": true, "rounds": int(sp.get("duration_rounds", 600)), "tick_cid": c.id})
	fx("burst", spot, spot, str(o.color), [], "buff")
	log_line("  %s takes shape (AC %d, %d HP, %d attack%s)." % [nm(o), int(o.ac), int(o.max_hp), int(o.vals.attacks), "" if int(o.vals.attacks) == 1 else "s"])
	if str(o.get("spirit_note", "")) != "":
		log_line("  [color=#a59cb5]%s[/color]" % str(o.spirit_note))
	return true

## Delayed Blast Fireball: a bead hangs at the point and bursts when the spell ends (concentration
## broken or dropped, the minute up, or the caster detonating it), 12d6 + 1d6 for each turn it waited.
func _sp_delayed_blast_fireball(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	if c.conc.get("spell", "") == sp.id:
		c.conc.bead = {"cell": ctx.cell, "dc": ctx.dc, "upl": ctx.upl, "extra": 0}
	log_line("  A glowing bead of fire hangs in the air, waiting.")
	return true

func _detonate_bead(c: Dictionary, e: Dictionary) -> void:
	var sp = Data.spell("delayed_blast_fireball")
	var cbd: Dictionary = sp.combat.duplicate(true)
	cbd.erase("special")
	cbd.erase("repeat")
	cbd.damage = [{"dice": Dice.add(str(cbd.damage[0].dice), "%dd6" % int(e.get("extra", 0))), "type": "fire"}]
	log_line("[b]The bead of fire bursts![/b]")
	var ctx = {"slot": int(sp.level) + int(e.get("upl", 0)), "upl": int(e.get("upl", 0)), "meta": "", "opts": {}, "entry": caster_entry(c, ""),
		"dc": int(e.get("dc", 15)), "attack": 0, "cell": e.get("cell", c.pos)}
	_generic_spell(c, sp, cbd, [], ctx)

func _on_spell_end(c: Dictionary, sp: String, held: Dictionary) -> void:
	if sp == "delayed_blast_fireball" and held.get("bead", null) is Dictionary:
		_detonate_bead(c, held.bead)
	if sp == "wall_of_stone":
		MapObjects.BLD.stone_wall_end(self, c)   # armory chat 27: permanent after 10 minutes, else it crumbles

## Meteor Swarm: up to four 40-ft spheres (ctx.opts.cells adds points to the one picked); a creature
## caught in several is hit only once.
func _sp_meteor_swarm(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var points: Array = [ctx.cell]
	for p in ctx.opts.get("cells", []):
		if p is Vector2i and points.size() < 4:
			points.append(p)
	var cells: Array = []
	for p in points:
		for q in area_cells(c, cbd.area, p, false):
			if not q in cells:
				cells.append(q)
	var sub: Dictionary = cbd.duplicate(true)
	sub.erase("special")
	ctx.cells = cells
	fx("area", c.pos, ctx.cell, "#ff8a3a", cells, "fire")
	var victims: Array = creatures_in_cells(cells)
	sub.target = "enemy"
	sub.erase("area")
	_generic_spell(c, sp, sub, victims, ctx)
	return true

## Gravity Fissure: the 100-ft line hits everything in it; creatures within 10 ft of the line (but not
## in it) are pulled toward it and take the damage too on a failed CON save.
func _sp_gravity_fissure(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var sub: Dictionary = cbd.duplicate(true)
	sub.erase("special")
	_generic_spell(c, sp, sub, targets, ctx)
	var line: Array = ctx.get("cells", [])
	var dmg = _spell_damage(c, sp, sub, ctx)
	for o in all_combatants():
		if not alive(o) or o.id == c.id or o.hp <= 0 or line.is_empty():
			continue
		var best: Vector2i = line[0]
		var bd: int = 999
		for q in line:
			if cheb(q, o.pos) < bd:
				bd = cheb(q, o.pos)
				best = q
		if bd == 0 or bd * 5 > 10:
			continue
		if saving_throw(o, "con", ctx.dc, c, {"spell": true}):
			continue
		pull_creature(o, Vector2(best) + Vector2(0.5, 0.5), 10)
		apply_damage(o, _roll_parts(c, dmg, false, ctx), c, {"spell": true})
	return true

# ================================================================ class features

## Turn Undead and the oath versions (Turn the Unholy, Turn the Faithless): each creature of the given
## types within 30 ft that can see or hear `c` makes a WIS save. On a failure it is turned for 1 minute
## or until it takes damage; Destroy Undead instead destroys undead of CR `destroy_cr` or lower.
func _turn_creatures(c: Dictionary, types: Array, dc: int, destroy_cr: float) -> void:
	fx("area", c.pos, c.pos, "#fff2a8", area_cells(c, {"shape": "emanation", "size": 30}, c.pos, true))
	var any = false
	for o in enemies_of(c):
		if not str(o.get("type", "")) in types or dist(c, o) > 30 or o.hp <= 0 or has_cond(o, "deafened") and has_cond(o, "blinded"):
			continue
		any = true
		if saving_throw(o, "wis", dc, c, {"magic": true, "cd": true, "cond": "turned"}):
			continue
		if o.type == "undead" and destroy_cr >= 0.0 and float(o.cr) <= destroy_cr and o.kind != "pc":
			log_line("  [color=#fff2a8]%s is destroyed by the holy power![/color]" % nm(o))
			fx("burst", o.pos, o.pos, "#fff2a8")
			destroy_creature(o, c)
		else:
			# Turned: it can't take reactions and spends its turns running from `c` (see _turned_turn);
			# damage breaks it.
			log_line("  %s is turned." % nm(o))
			add_effect(o, {"name": "Turned", "tag": "turned", "mods": {"no_reactions": true}, "end_on_damage": true, "src": c.id, "rounds": 10, "tick_cid": c.id})
	if not any:
		log_line("  No creature it can affect is close enough.")

## Paladin auras that act on an enemy starting its turn: Holy Nimbus (10 radiant in its bright light, 30 ft),
## Aura of Conquest (psychic damage equal to half the paladin level to a creature frightened of the paladin) and
## Avenging Angel's aura of menace (a WIS save once per battle).
func _paladin_turn_start(c: Dictionary) -> void:
	for p in all_combatants():
		if p.id == c.id or not alive(p) or not alive(c) or c.hp <= 0 or not hostile(p, c) or not same_space(p, c):
			continue
		if has_tag(p, "holy_nimbus") and dist(p, c) <= 30 and los(p, c):
			log_line("%s is seared by %s's Holy Nimbus." % [nm(c), nm(p)])
			apply_damage(c, [{"amount": 10, "type": "radiant"}], p, {"magic": true})
		if alive(c) and c.hp > 0 and p.get("features", {}).has("aura_of_conquest") and not is_incapacitated(p) \
				and dist(p, c) <= paladin_aura(p) and frightened_of(c, p):
			log_line("%s writhes in %s's Aura of Conquest." % [nm(c), nm(p)])
			apply_damage(c, [{"amount": int(p.class_levels.get("paladin", 7)) / 2, "type": "psychic"}], p, {"magic": true})
		_angel_menace(p, c)

## Is `c` frightened of `p` right now (an unsuppressed fear effect that `p` caused)?
func frightened_of(c: Dictionary, p: Dictionary) -> bool:
	return c.effects.any(func(e): return e.get("cond", "") == "frightened" and str(e.get("src", "")) == p.id) and has_cond(c, "frightened")

## Avenging Angel (Oath of Vengeance 20th): the first time in a battle an enemy enters the 30 ft aura of menace or
## starts its turn there, it makes a WIS save against the paladin's spell save DC or is frightened of the
## paladin for 1 minute or until it takes damage (attacks against it have advantage: see attack_advantage).
func _angel_menace(p: Dictionary, c: Dictionary) -> void:
	if not s.in_combat or not alive(c) or c.hp <= 0 or not hostile(p, c) or dist(p, c) > 30:
		return
	for e in p.effects:
		if e.get("tag", "") != "avenging_angel":
			continue
		if not e.get("menaced", null) is Dictionary:
			e.menaced = {}
		if e.menaced.has(c.id):
			return
		e.menaced[c.id] = true
		log_line("%s faces %s's aura of menace." % [nm(c), nm(p)])
		if not saving_throw(c, "wis", int(p.vals.get("cd_dc_cha", 10)), p, {"magic": true, "cond": "frightened"}):
			add_effect(c, {"name": "Frightened (Avenging Angel)", "tag": "angel_fear", "cond": "frightened", "src": p.id, "end_on_damage": true, "rounds": 10, "tick_cid": p.id})
			sync_move(c)
		return

## Balm of Peace (Peace Domain): the cleric moves up to its speed to `dest` without provoking opportunity attacks
## (this doesn't use its movement); every other friendly creature it comes within 5 ft of on the way (start
## included) regains 2d6 + WIS HP (at least 1), once each.
func _balm_of_peace(c: Dictionary, dest: Vector2i) -> void:
	log_line("%s moves in a [b]Balm of Peace[/b]." % nm(c))
	var healed: Dictionary = {}
	var mend := func() -> void:
		for o in all_combatants():
			if o.id == c.id or healed.has(o.id) or not alive(o) or o.death.get("dead", false) or hostile(c, o) or dist(c, o) > 5:
				continue
			if int(o.hp) >= eff_max_hp(o):
				continue
			healed[o.id] = true
			heal_creature(o, maxi(1, Dice.roll("2d6").total + int(c.mods.wis)), c, "Balm of Peace")
	mend.call()
	if dest == c.pos:
		return
	var reach: Dictionary = reachable(c, maxi(5, int(c.speed)))
	var path: Array = path_to(c, dest, reach)
	var walked: Array = [c.pos]
	var prev: Vector2i = c.pos
	for step in path:
		c.pos = step
		walked.append(step)
		_zone_enter(c, prev, step)
		prev = step
		if not alive(c) or c.hp <= 0:
			break
		mend.call()
	if walked.size() > 1:
		c.facing = [signi(walked[-1].x - walked[-2].x), signi(walked[-1].y - walked[-2].y)]
		events.append({"t": "move", "cid": c.id, "path": walked})
		release_broken_grapples()

## Divine Domain features: checks made before anything is spent (false: refused, with the reason logged).
func _cleric_feature_ok(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> bool:
	var no := func(why: String) -> bool:
		log_line("[color=#888]%s[/color]" % why)
		return false
	match a.id:
		"balm_of_peace":
			if cellp != c.pos:
				var reach: Dictionary = reachable(c, maxi(5, int(c.speed)))
				if not reach.has(cellp) or reach[cellp].get("occupied", false):
					return no.call("%s can't get there with Balm of Peace (up to %d ft of movement)." % [c.name, int(c.speed)])
		"steps_of_night":
			if Lighting.level_at(self, c.pos) == Lighting.BRIGHT:
				return no.call("Steps of Night needs dim light or darkness.")
		"read_thoughts":
			if t.is_empty() or t.id == c.id:
				return false
			if t.id in c.get("rt_immune", []):
				return no.call("%s resisted Read Thoughts already: not again until a long rest." % t.name)
			if not can_see(c, t):
				return no.call("%s can't see %s%s." % [c.name, t.name, sight_reason(c, t)])
		"read_thoughts_suggestion":
			var rt := C(str(a.get("rt_target", "")))
			if rt.is_empty() or not alive(rt) or not effects_named(rt, "read_thoughts").any(func(e): return str(e.get("src", "")) == c.id):
				return no.call("You aren't reading that creature's thoughts any more.")
			if dist(c, rt) > 30:
				return no.call("Suggestion reaches 30 ft.")
		"invoke_duplicity":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp, c.id).is_empty():
				return no.call("The duplicate needs an unoccupied space.")
		"move_duplicity":
			var de: Dictionary = {}
			for e in c.effects:
				if e.get("eid", "") == a.get("eid", ""):
					de = e
			if de.is_empty() or not in_bounds(cellp) or blocks_move(cellp):
				return no.call("The duplicate can't go there.")
			if dist_to_cell(c, cellp) > 120:
				return no.call("A duplicate must stay within 120 ft of you.")
			for q in de.get("dups", []):
				if cheb(q, cellp) * 5 > 30:
					return no.call("A duplicate moves up to 30 ft.")
		"vigilant_blessing", "blessing_of_the_trickster":
			if t.is_empty() or not alive(t) or hostile(c, t):
				return false
		"knowledge_of_the_ages":
			if not Data.SKILLS.has(str(opts.get("skill", ""))):
				return no.call("Pick a skill for Knowledge of the Ages.")
		"eyes_of_night":
			if res_left(c, "eyes_of_night") <= 0 and lowest_slot(c, 1) <= 0:
				return no.call("No uses of Eyes of Night or spell slots left.")
		"divine_intervention":
			if int(c.get("di_wait", 0)) > 0:
				return no.call("Your deity answered recently; you must wait.")
		"cleansing_touch":
			if t.is_empty() or not alive(t) or (t.id != c.id and hostile(c, t)):
				return no.call("Cleansing Touch works on yourself or a willing creature.")
			if _cleansable(c, t).is_empty():
				return no.call("No spell on %s to end." % t.name)
		"living_legend":
			if res_left(c, "living_legend") <= 0 and lowest_slot(c, 5) <= 0:
				return no.call("Living Legend needs a long rest or a 5th-level spell slot.")
		"abjure_enemy", "vow_of_enmity", "natures_wrath":
			if t.is_empty() or t.id == c.id:
				return false
			if not can_see(c, t):
				return no.call("%s can't see %s%s." % [c.name, t.name, sight_reason(c, t)])
	return true

## Cleansing Touch: the effects of the one spell it would end on `t` (all of that spell from that caster), or [].
## A spell cast by an enemy comes first (a crippling one before the rest); otherwise any spell on `t`.
func _cleansable(c: Dictionary, t: Dictionary) -> Array:
	var best: Dictionary = {}
	var best_v := -1
	for e in t.effects:
		var sid := str(e.get("spell", ""))
		if sid == "" or Data.spell(sid).is_empty():
			continue
		var esrc := C(str(e.get("src", "")))
		var v := 0
		if not esrc.is_empty() and hostile(esrc, t):
			v = 10
			if str(e.get("cond", "")) in ["paralyzed", "stunned", "petrified", "incapacitated", "unconscious", "charmed", "frightened", "restrained", "blinded"]:
				v = 20
		if v > best_v:
			best_v = v
			best = e
	if best.is_empty():
		return []
	return t.effects.filter(func(e): return str(e.get("spell", "")) == str(best.spell) and str(e.get("src", "")) == str(best.get("src", "")))

func _feature(c: Dictionary, a: Dictionary, targets: Array, cellp: Vector2i, params: Dictionary) -> bool:
	var opts: Dictionary = params.get("opts", {})
	var t: Dictionary = targets[0] if targets.size() > 0 else {}
	# Checks that must pass before anything is spent.
	if not _cleric_feature_ok(c, a, t, cellp, opts):
		return false
	match a.id:
		"magic_stone_drop":
			if not in_bounds(cellp) or blocks_move(cellp) or _held_stone(c, a.get("eid", "")).is_empty():
				log_line("[color=#888]A stone can't be set down there.[/color]")
				return false
		"magic_stone_pickup":
			if stones_at(cellp).is_empty():
				log_line("[color=#888]There is no magic stone there.[/color]")
				return false
		"magic_stone_give":
			if _held_stone(c, a.get("eid", "")).is_empty():
				return false
			if t.is_empty() or t.id == c.id or not alive(t) or t.hp <= 0 or hostile(c, t):
				log_line("[color=#888]%s can't take a magic stone.[/color]" % str(t.get("name", "That creature")))
				return false
		"lay_on_hands":
			if t.is_empty():
				return false
			if str(t.get("type", "")) in ["undead", "construct"]:
				log_line("[color=#888]Lay on Hands has no effect on undead or constructs.[/color]")
				return false
			if opts.get("cure", false):
				if res_left(c, "lay_on_hands") < 5:
					log_line("[color=#888]Curing a poison or disease takes 5 points from the pool.[/color]")
					return false
				if not has_cond(t, "poisoned") and not t.effects.any(func(e): return e.get("disease", false)):
					log_line("[color=#888]%s isn't poisoned or diseased.[/color]" % nm(t))
					return false
			elif t.hp >= t.max_hp:
				log_line("[color=#888]%s is already at full health.[/color]" % nm(t))
				return false
		"summon_wildfire_spirit":
			if not in_bounds(cellp) or dist_to_cell(c, cellp) > 30 or blocks_move(cellp) or not creature_at(cellp).is_empty():
				log_line("[color=#888]The spirit needs an open space within 30 ft.[/color]")
				return false
		"harness_divine_power":
			var hl := int(str(opts.get("slot_level", "0")))
			if res_left(c, "channel_divinity") <= 0 or hl <= 0 or hl > ceili(int(c.prof) / 2.0) or hl > c.slots_max.size() or int(c.slots_used[hl - 1]) <= 0:
				log_line("[color=#888]Harness Divine Power can't regain that slot.[/color]")
				return false
		"moon_heal":
			var ml0 := int(str(opts.get("slot_level", "0")))
			if c.form.is_empty() or (ml0 > 0 and slots_free(c, ml0) <= 0) or (ml0 <= 0 and lowest_slot(c, 1) <= 0):
				log_line("[color=#888]No spell slot of that level to spend.[/color]")
				return false
		"adjust_density":
			if t.is_empty() or int(t.get("sz", 1)) > 2:
				log_line("[color=#888]%s is too large to change (Large or smaller only).[/color]" % (nm(t) if not t.is_empty() else "That"))
				return false
	if not _subclass_feature_ok(c, a, t, cellp, opts):
		return false
	if a.get("res", "") != "" and not a.id.begins_with("fom_"):
		spend_res(c, a.res, int(a.get("res_n", 1)))
	pay(c, a.cost, a.id == "sustain_spell")
	if _subclass_feature(c, a, t, targets, cellp, opts):
		return true
	var lv: int = c.level
	match a.id:
		"rage":
			add_effect(c, {"name": "Rage", "tag": "rage", "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s flies into a [color=#ff5050][b]RAGE[/b][/color]!" % nm(c))
			fx("burst", c.pos, c.pos, "#ff4040", [], "rage")
			# A raging barbarian can't cast spells or concentrate on them.
			end_concentration(c)
			# The rage lasts past this turn only if it attacks a hostile creature or takes damage.
			c.rage_kept = false
			_on_rage_start(c, opts)
		"end_rage":
			remove_effects_where(c, func(e): return e.get("tag", "") in ["rage", "beast_form", "wild_surge"])
			_beyond_death_lapse(c)
		"frenzy", "war_priest", "war_magic", "battle_magic", "polearm_master", "gwm_bonus", "spiritual_weapon_attack", "luminous_arrow", "martial_arts":
			if a.id == "frenzy":
				c.frenzied = true
			if a.id == "gwm_bonus":
				c.turn.gwm_bonus = false
			_attack_with(c, t, a.atk, {"bonus_attack": true})
		"swift_quiver":
			log_line("%s draws twice from the Swift Quiver." % nm(c))
			for i in 2:
				if t.is_empty() or not alive(t) or t.hp <= 0:
					t = _nearest_enemy_in_range(c, a.atk)
				if t.is_empty():
					break
				_attack_with(c, t, a.atk, {"bonus_attack": true})
		"sustain_spell":
			_sustain_spell(c)
		"dragons_breath":
			var be: Dictionary = {}
			for e in c.effects:
				if e.get("eid", "") == a.get("eid", ""):
					be = e
			var br: Dictionary = be.get("breath", {})
			if not br.is_empty():
				var src = C(be.get("src", ""))
				var cells = area_cells(c, a.area, cellp, true)
				var bt: String = str(br.get("type", "fire"))
				fx("area", c.pos, cellp, _dmg_color([{"type": bt}]), cells, _dmg_sfx([{"type": bt}]))
				log_line("%s exhales a blast of %s (Dragon's Breath)!" % [nm(c), bt])
				var broll: int = Dice.roll(str(br.dice)).total
				for o in creatures_in_cells(cells, c.id):
					var bok = saving_throw(o, str(br.get("save", "dex")), int(be.get("dc", 13)), src if not src.is_empty() else c, {"spell": true, "dmg_type": bt})
					var bdmg: int = broll
					if br.get("save", "dex") == "dex" and o.features.has("evasion"):
						bdmg = 0 if bok else bdmg / 2
					elif bok:
						bdmg = bdmg / 2
					apply_damage(o, [{"amount": bdmg, "type": bt}], c, {"spell": true})
		"vampiric_touch_attack":
			_attack_with(c, t, a.atk, {})
		"magic_stone_throw":
			var se = _held_stone(c, a.get("eid", ""))
			if not se.is_empty():
				se.uses = int(se.uses) - 1
				if int(se.uses) <= 0:
					remove_effect(c, se.eid)
			_attack_with(c, t, a.atk, {})
		"magic_stone_drop":
			var de = _held_stone(c, a.get("eid", ""))
			if de.is_empty():
				return false
			put_stone_down(c, de, cellp)
			log_line("%s sets a magic stone down." % nm(c))
		"magic_stone_pickup":
			var here = stones_at(cellp)
			if here.is_empty():
				log_line("[color=#888]There is no magic stone there.[/color]")
				return false
			var it: Dictionary = here[0]
			ground_items().erase(it)
			if s.in_combat:
				c.turn.interacted = true
			_take_stone(c, it)
			log_line("%s picks up a magic stone." % nm(c))
		"magic_stone_give":
			var ge = _held_stone(c, a.get("eid", ""))
			if ge.is_empty():
				return false
			if s.in_combat:
				c.turn.interacted = true
			_take_stone(t, ge)
			ge.uses = int(ge.uses) - 1
			if int(ge.uses) <= 0:
				remove_effect(c, ge.eid)
			log_line("%s hands a magic stone to %s." % [nm(c), nm(t)])
		"bardic_inspiration":
			give_bardic(c, t)
			log_line("%s inspires %s." % [nm(c), nm(t)])
		"second_wind":
			heal_creature(c, Dice.roll("1d10+%d" % c.class_levels.get("fighter", 1)).total, c, "Second Wind")
		"action_surge":
			c.turn.action = int(c.turn.action) + 1
			c.turn.surged = true
			log_line("%s surges into action!" % nm(c))
		"fighting_spirit":
			add_effect(c, {"name": "Fighting Spirit", "tag": "fighting_spirit", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			var f_lv: int = c.class_levels.get("fighter", 3)
			grant_temp_hp(c, 5 if f_lv < 10 else (10 if f_lv < 15 else 15), "Fighting Spirit")
		"flurry_of_blows":
			c.turn.flurry = true
			var ua = _unarmed(c)
			log_line("%s unleashes a Flurry of Blows!" % nm(c))
			for i in 2:
				if not alive(t) or t.hp <= 0:
					break
				_attack_with(c, t, ua, {"flurry": true})
			# Intoxicated Frenzy (Drunken Master 17th): up to three more strikes, each at a different creature.
			if c.features.has("intoxicated_frenzy"):
				var extra := 0
				for o in enemies_of(c):
					if extra >= 3:
						break
					if o.id != t.id and alive(o) and o.hp > 0 and dist(c, o) <= int(ua.get("reach", 5)):
						_attack_with(c, o, ua, {"flurry": true})
						extra += 1
			# Drunken Technique (Drunken Master 3rd): Disengage and +10 ft walking speed this turn.
			if c.features.has("drunken_technique"):
				c.turn.disengaged = true
				c.turn.speed_bonus = int(c.turn.get("speed_bonus", 0)) + 10
				sync_move(c)
		"patient_defense":
			add_effect(c, {"name": "Dodging", "tag": "dodge", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
		"step_of_the_wind":
			c.turn.dashes = int(c.turn.get("dashes", 0)) + 1
			c.turn.disengaged = true
			sync_move(c)
			log_line("%s moves like the wind." % nm(c))
		"hand_of_healing":
			heal_creature(t, Dice.roll("1d%d+%d" % [int(c.vals.martial_die), int(c.mods.wis)]).total, c, "Hand of Healing")
		"lay_on_hands":
			# The pool was charged 1 point up front; settle the real cost here.
			var pool: int = res_left(c, "lay_on_hands") + 1
			if opts.get("cure", false):
				# 5 points: one disease (all of it) or one poison.
				var sick: Array = t.effects.filter(func(e): return e.get("disease", false))
				if not sick.is_empty():
					var d0: Dictionary = sick[0]
					remove_effects_where(t, func(e): return e.get("disease", false) and str(e.get("spell", "")) == str(d0.get("spell", "")) and str(e.get("src", "")) == str(d0.get("src", "")))
					log_line("%s lays hands on %s and cures the disease." % [nm(c), nm(t)])
				else:
					var pz: Array = t.effects.filter(func(e): return e.get("cond", "") == "poisoned")
					if not pz.is_empty():
						remove_effect(t, pz[0].eid)
					log_line("%s lays hands on %s and neutralizes the poison." % [nm(c), nm(t)])
				c.resources.lay_on_hands.cur = maxi(0, pool - 5)
			else:
				var need: int = maxi(0, t.max_hp - maxi(t.hp, 0))
				var want: int = int(opts.get("amount", 0))
				var amt: int = mini(mini(need, pool), want if want > 0 else need)
				amt = maxi(1, amt)
				c.resources.lay_on_hands.cur = maxi(0, pool - amt)
				heal_creature(t, amt, c, "Lay on Hands")
		"turn_undead":
			log_line("%s presents a holy symbol: [b]Turn Undead[/b]!" % nm(c))
			var cl: int = c.class_levels.get("cleric", 2)
			var destroy_cr = -1.0 if cl < 5 else (0.5 if cl < 8 else (1.0 if cl < 11 else (2.0 if cl < 14 else (3.0 if cl < 17 else 4.0))))
			_turn_creatures(c, ["undead"], int(c.vals.cd_dc_wis), destroy_cr)
		"turn_the_unholy":
			log_line("%s raises a holy symbol: [b]Turn the Unholy[/b]!" % nm(c))
			_turn_creatures(c, ["fiend", "undead"], int(c.vals.cd_dc_cha), -1.0)
		"turn_the_faithless":
			log_line("%s speaks a primal word: [b]Turn the Faithless[/b]!" % nm(c))
			_turn_creatures(c, ["fey", "fiend"], int(c.vals.cd_dc_cha), -1.0)
		"abjure_enemy":
			log_line("%s abjures %s!" % [nm(c), nm(t)])
			var dis: bool = t.get("type", "") in ["fiend", "undead"]
			if t.tags.has("frightened_immune") or "frightened" in t.get("cond_immune", []) or _effect_cond_immune(t, "frightened"):
				# "Must make a Wisdom saving throw, unless it is immune to being frightened": no save, no effect.
				log_line("  %s is immune to fear and ignores the abjuration." % nm(t))
			elif not saving_throw(t, "wis", int(c.vals.cd_dc_cha), c, {"magic": true, "cd": true, "cond": "frightened", "dis": dis}):
				# Frightened with speed 0 (no bonus to its speed either) for 1 minute, or until it takes any damage.
				add_effect(t, {"name": "Abjured", "cond": "frightened", "src": c.id, "mods": {"speed_mult": 0}, "end_on_damage": true, "rounds": 10, "tick_cid": c.id})
			else:
				# A success still halves its speed for 1 minute, or until it takes any damage.
				add_effect(t, {"name": "Abjured (slowed)", "src": c.id, "mods": {"speed_mult": 0.5}, "end_on_damage": true, "rounds": 10, "tick_cid": c.id})
			sync_move(t)
		"preserve_life":
			var pool: int = 5 * c.class_levels.get("cleric", 2)
			var hurt = allies_of(c).filter(func(o): return dist(c, o) <= 30 and o.hp < o.max_hp / 2 and not str(o.get("type", "")) in ["undead", "construct"] and not o.death.dead)
			hurt.sort_custom(func(x, y): return x.hp < y.hp)
			for o in hurt:
				var give = mini(pool, o.max_hp / 2 - maxi(0, o.hp))
				if give > 0:
					heal_creature(o, give, c, "Preserve Life")
					pool -= give
		"radiance_of_the_dawn":
			fx("area", c.pos, c.pos, "#fff2a8", area_cells(c, {"shape": "emanation", "size": 30}, c.pos, true))
			# Any magical darkness within 30 ft is dispelled.
			var dark_before: int = s.get("zones", []).size()
			s.zones = s.get("zones", []).filter(func(z): return not (str(z.get("data", {}).get("obscure", "")) == "darkness" and z.get("cells", []).any(func(q): return dist_to_cell(c, q) <= 30)))
			if s.zones.size() < dark_before:
				log_line("  The dawn light dispels the magical darkness.")
			var dawn: int = Dice.roll("2d10+%d" % c.class_levels.get("cleric", 2)).total
			for o in enemies_of(c):
				# Total cover (a wall in the way) protects.
				if dist(c, o) <= 30 and los(c, o):
					var ok = saving_throw(o, "con", int(c.vals.cd_dc_wis), c, {"magic": true})
					var dmg: int = dawn
					apply_damage(o, [{"amount": dmg / 2 if ok else dmg, "type": "radiant"}], c, {"magic": true})
		"twilight_sanctuary":
			add_effect(c, {"name": "Twilight Sanctuary", "tag": "twilight_sanctuary", "src": c.id, "rounds": 10, "tick_cid": c.id,
				"aura": {"radius": 30, "allies_only": true, "include_self": true, "trigger": "end_turn", "twilight": true,
					"temp_hp": "1d6+%d" % c.class_levels.get("cleric", 2), "half_cover": c.features.has("twilight_shroud")}})
			log_line("%s is wreathed in a sphere of twilight." % nm(c))
		"balm_of_peace":
			_balm_of_peace(c, cellp)
		"path_to_the_grave":
			add_effect(t, {"name": "Path to the Grave", "tag": "path_to_grave", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s marks %s for the grave." % [nm(c), nm(t)])
		"knowledge_of_the_ages":
			var skill := str(opts.get("skill", ""))
			add_effect(c, {"name": "Knowledge of the Ages (%s)" % Data.pretty(skill), "tag": "knowledge_of_the_ages", "skill": skill, "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s draws on divine knowledge: proficient in %s for 10 minutes." % [nm(c), Data.pretty(skill)])
		"read_thoughts":
			log_line("%s reaches into the mind of %s (Read Thoughts)." % [nm(c), nm(t)])
			if saving_throw(t, "wis", int(c.vals.cd_dc_wis), c, {"magic": true}):
				if not c.get("rt_immune", null) is Array:
					c.rt_immune = []
				c.rt_immune.append(t.id)
				log_line("  %s keeps its thoughts to itself." % nm(t))
			else:
				add_effect(t, {"name": "Thoughts read", "tag": "read_thoughts", "src": c.id, "rounds": 10, "tick_cid": c.id})
				log_line("  %s's surface thoughts lie open to %s." % [nm(t), nm(c)])
		"read_thoughts_suggestion":
			var rt := C(str(a.get("rt_target", "")))
			var sug: Dictionary = Data.spell("suggestion")
			var scb: Dictionary = sug.get("combat", {}) if sug.get("combat", null) is Dictionary else {}
			for e in rt.effects:
				if e.get("tag", "") == "read_thoughts" and str(e.get("src", "")) == c.id:
					e.suggested = true
			log_line("%s casts [b][color=#c8a0ff]Suggestion[/color][/b] on %s without a slot; it can't resist (Read Thoughts)." % [nm(c), nm(rt)])
			start_concentration(c, "suggestion", str(sug.get("name", "Suggestion")))
			_apply_spell_effect(c, sug, scb, rt, int(c.vals.cd_dc_wis), {"slot": 2, "upl": 0, "opts": {}})
		"invoke_duplicity":
			end_concentration(c)
			var dups: Array = [cellp]
			if c.features.has("improved_duplicity"):
				# Up to four duplicates: the rest appear around the first.
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
					var q: Vector2i = cellp + d
					if dups.size() < 4 and in_bounds(q) and not blocks_move(q) and creature_at(q).is_empty() and dist_to_cell(c, q) <= 30:
						dups.append(q)
			start_concentration(c, "invoke_duplicity", "Invoke Duplicity")
			add_effect(c, {"name": "Invoke Duplicity", "tag": "duplicity", "src": c.id, "dups": dups, "conc": true, "spell": "invoke_duplicity", "rounds": 10, "tick_cid": c.id})
			for q in dups:
				fx("burst", q, q, "#c8a0ff")
			log_line("%s conjures %s." % [nm(c), "illusory duplicates" if dups.size() > 1 else "an illusory duplicate"])
		"move_duplicity":
			for e in c.effects:
				if e.get("eid", "") == a.get("eid", ""):
					var old: Array = e.get("dups", [])
					var moved: Array = [cellp]
					# Improved Duplicity: every duplicate moves; the others keep their places around the first.
					for i in range(1, old.size()):
						var q: Vector2i = cellp + (old[i] - old[0])
						moved.append(q if in_bounds(q) and not blocks_move(q) else cellp)
					e.dups = moved
					fx("burst", cellp, cellp, "#c8a0ff")
			log_line("%s's duplicate glides to a new spot." % nm(c))
		"cloak_of_shadows":
			add_effect(c, {"name": "Cloak of Shadows", "cond": "invisible", "breaks": true, "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s vanishes into the shadows." % nm(c))
		"orders_demand":
			log_line("%s issues an [b]Order's Demand[/b]!" % nm(c))
			for o in enemies_of(c):
				if dist(c, o) > 30 or o.hp <= 0:
					continue
				# It has to see or hear the cleric.
				if not can_see(o, c) and has_cond(o, "deafened"):
					continue
				if not saving_throw(o, "wis", int(c.vals.cd_dc_wis), c, {"magic": true, "cond": "charmed"}):
					add_effect(o, {"name": "Order's Demand", "cond": "charmed", "src": c.id, "end_on_damage": true, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"divine_intervention":
			var cl_lv: int = c.class_levels.get("cleric", 10)
			var r100: int = Dice.d(100)
			var ok_di: bool = cl_lv >= 20 or r100 <= cl_lv
			dice_event(c.id, "Divine Intervention (≤ %d)" % cl_lv, [{"s": 100, "v": r100}], 0, r100, "SUCCESS" if ok_di else "FAIL", "", "check")
			if ok_di:
				# Seven days before it can be tried again (counted in long rests).
				c.di_wait = 7
				log_line("[color=#ffd166][b]%s's deity answers the call! (d100: %d)[/b] The DM decides how it intervenes.[/color]" % [nm(c), r100])
				fx("burst", c.pos, c.pos, "#ffd166")
			else:
				log_line("%s calls for Divine Intervention, but no answer comes (d100: %d, needed %d or lower)." % [nm(c), r100, cl_lv])
		"corona_of_light":
			add_effect(c, {"name": "Corona of Light", "tag": "corona_of_light", "spell": "corona_of_light", "light_ft": 90, "light_bright": 60, "light_level": 99,
				"src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s blazes with a corona of sunlight!" % nm(c))
			fx("burst", c.pos, c.pos, "#fff2a8")
		"eyes_of_night":
			if res_left(c, "eyes_of_night") > 0:
				spend_res(c, "eyes_of_night")
			else:
				var eslot: int = lowest_slot(c, 1)
				spend_slot(c, eslot)
				log_line("  (spending a level %d spell slot)" % eslot)
			var who: Array = allies_of(c, false).filter(func(o): return dist(c, o) <= 10 and o.hp > 0)
			who.sort_custom(func(x, y): return dist(c, x) < dist(c, y))
			who = who.slice(0, maxi(1, int(c.mods.wis)))
			for o in who:
				add_effect(o, {"name": "Eyes of Night", "senses": "darkvision 300 ft", "src": c.id, "rounds": 600, "tick_cid": c.id})
			log_line("%s shares the Eyes of Night with %s." % [nm(c), ", ".join(who.map(func(o): return nm(o))) if not who.is_empty() else "no one nearby"])
		"vigilant_blessing":
			for o in all_combatants():
				remove_effects_where(o, func(e): return e.get("tag", "") == "vigilant_blessing" and str(e.get("src", "")) == c.id)
			add_effect(t, {"name": "Vigilant Blessing", "tag": "vigilant_blessing", "src": c.id, "rounds": 999999, "tick_cid": "none"})
			log_line("%s blesses %s with vigilance (advantage on the next initiative roll)." % [nm(c), nm(t)])
		"steps_of_night":
			add_effect(c, {"name": "Steps of Night", "tag": "steps_of_night", "src": c.id, "mods": {"fly": int(c.speed)}, "rounds": 10, "tick_cid": c.id})
			sync_move(c)
			log_line("%s rises on wings of shadow (flying %d ft)." % [nm(c), int(c.speed)])
		"blessing_of_the_trickster":
			for o in all_combatants():
				remove_effects_where(o, func(e): return e.get("tag", "") == "trickster_blessing" and str(e.get("src", "")) == c.id)
			add_effect(t, {"name": "Blessing of the Trickster", "tag": "trickster_blessing", "src": c.id, "rounds": 600, "tick_cid": c.id})
			log_line("%s blesses %s with a trickster's stealth." % [nm(c), nm(t)])
		"eyes_of_the_grave":
			var seen: Array = []
			for o in all_combatants():
				if alive(o) and o.hp > 0 and str(o.get("type", "")) == "undead" and o.id != c.id and dist(c, o) <= 60 and los(c, o):
					seen.append(o)
					fx("burst", o.pos, o.pos, "#9fe6a0")
					add_effect(o, {"name": "Sensed by Eyes of the Grave", "tag": "grave_sensed", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			if seen.is_empty():
				log_line("%s senses no undead within 60 ft." % nm(c))
			else:
				log_line("%s senses the undead: %s." % [nm(c), ", ".join(seen.map(func(o): return "%s (%d ft)" % [nm(o), dist(c, o)]))])
		"sacred_weapon":
			# The weapon glows (bright light 20 ft, dim 20 ft more; it isn't a spell, so Darkness doesn't snuff it).
			add_effect(c, {"name": "Sacred Weapon", "tag": "sacred_weapon", "src": c.id, "rounds": 10, "tick_cid": c.id,
				"spell": "sacred_weapon", "light_ft": 40, "light_bright": 20, "light_level": 99})
			log_line("%s's weapon blazes with holy light (+%d to hit)." % [nm(c), maxi(1, int(c.mods.cha))])
		"vow_of_enmity":
			add_effect(t, {"name": "Vow of Enmity", "tag": "vow_of_enmity", "src": c.id, "rounds": 10, "tick_cid": c.id})
		"natures_wrath":
			# STR or DEX, the creature's choice (and again for each repeat save); the vines hold until it breaks free.
			var nab: String = best_save(t, ["str", "dex"])
			if not saving_throw(t, nab, int(c.vals.cd_dc_cha), c, {"magic": true, "cd": true, "cond": "restrained"}):
				add_effect(t, {"name": "Entangled (Nature's Wrath)", "cond": "restrained", "src": c.id, "save_ends": {"ability": "str", "either": ["str", "dex"], "dc": int(c.vals.cd_dc_cha)}, "cd": true, "rounds": 9999, "tick_cid": c.id})
				sync_move(t)
		"conquering_presence":
			log_line("%s exudes a [b]Conquering Presence[/b]!" % nm(c))
			for o in enemies_of(c):
				if dist(c, o) <= 30 and alive(o) and o.hp > 0 and can_see(c, o) and not saving_throw(o, "wis", int(c.vals.cd_dc_cha), c, {"magic": true, "cd": true, "cond": "frightened"}):
					add_effect(o, {"name": "Frightened (Conquering Presence)", "cond": "frightened", "src": c.id, "save_ends": {"ability": "wis", "dc": int(c.vals.cd_dc_cha)}, "cd": true, "rounds": 10, "tick_cid": c.id})
		"peerless_athlete":
			add_effect(c, {"name": "Peerless Athlete", "tag": "peerless_athlete", "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s is filled with peerless athleticism." % nm(c))
		"emissary_of_peace":
			add_effect(c, {"name": "Emissary of Peace", "tag": "emissary_of_peace", "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s speaks with a peacemaker's grace (+5 Persuasion)." % nm(c))
		"divine_sense":
			var sensed: Array = []
			for o in all_combatants():
				if alive(o) and o.hp > 0 and o.id != c.id and str(o.get("type", "")) in ["celestial", "fiend", "undead"] and dist(c, o) <= 60 and los(c, o):
					sensed.append(o)
					fx("burst", o.pos, o.pos, "#fff2a8")
					add_effect(o, {"name": "Sensed by Divine Sense", "tag": "divine_sensed", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			if sensed.is_empty():
				log_line("%s senses no celestial, fiend or undead within 60 ft." % nm(c))
			else:
				log_line("%s senses: %s." % [nm(c), ", ".join(sensed.map(func(o): return "%s (%s, %d ft)" % [nm(o), o.type, dist(c, o)]))])
		"cleansing_touch":
			var gone: Array = _cleansable(c, t)
			var gsid: String = str(gone[0].spell)
			var gsrc := C(str(gone[0].get("src", "")))
			for e in gone:
				remove_effect(t, e.eid)
				if e.get("form_effect", false):
					end_wild_shape(t)
			log_line("%s's touch ends %s on %s (Cleansing Touch)." % [nm(c), Data.spell(gsid).get("name", gsid), nm(t)])
			if not gsrc.is_empty() and gsrc.get("conc", {}).get("spell", "") == gsid and not _spell_still_active(gsrc.id, gsid):
				end_concentration(gsrc, true)
			refresh_teams()
			sync_move(t)
		"holy_nimbus":
			add_effect(c, {"name": "Holy Nimbus", "tag": "holy_nimbus", "src": c.id, "rounds": 10, "tick_cid": c.id,
				"spell": "holy_nimbus", "light_ft": 60, "light_bright": 30, "light_level": 99})
			fx("burst", c.pos, c.pos, "#fff2a8")
			log_line("%s blazes with a [b]Holy Nimbus[/b]!" % nm(c))
		"elder_champion":
			add_effect(c, {"name": "Elder Champion", "tag": "elder_champion", "src": c.id, "rounds": 10, "tick_cid": c.id})
			fx("burst", c.pos, c.pos, "#9fe6a0")
			log_line("%s takes the form of an [b]Elder Champion[/b]!" % nm(c))
		"avenging_angel":
			add_effect(c, {"name": "Avenging Angel", "tag": "avenging_angel", "src": c.id, "rounds": 600, "tick_cid": c.id, "mods": {"fly": 60}, "menaced": {}})
			fx("burst", c.pos, c.pos, "#fff2a8")
			log_line("%s spreads spectral wings: an [b]Avenging Angel[/b]!" % nm(c))
			sync_move(c)
			# Creatures already inside the aura make their save when they first start a turn there.
		"invincible_conqueror":
			add_effect(c, {"name": "Invincible Conqueror", "tag": "invincible_conqueror", "src": c.id, "rounds": 10, "tick_cid": c.id, "mods": {"resist": Data.DAMAGE_TYPES.duplicate()}})
			fx("burst", c.pos, c.pos, "#ff9a5a")
			log_line("%s becomes an [b]Invincible Conqueror[/b]!" % nm(c))
		"living_legend":
			if res_left(c, "living_legend") > 0:
				spend_res(c, "living_legend")
			else:
				spend_slot(c, lowest_slot(c, 5))
			add_effect(c, {"name": "Living Legend", "tag": "living_legend", "src": c.id, "rounds": 10, "tick_cid": c.id})
			fx("burst", c.pos, c.pos, "#ffd166")
			log_line("%s becomes a [b]Living Legend[/b]!" % nm(c))
		"emboldening_bond":
			# A new bond replaces the old one.
			for o in all_combatants():
				remove_effects_where(o, func(e): return e.get("tag", "") == "bonded" and str(e.get("src", "")) == c.id)
			var group = allies_of(c).filter(func(o): return dist(c, o) <= 30 and alive(o) and o.hp > 0)
			group.sort_custom(func(x, y): return dist(c, x) < dist(c, y))
			for o in group.slice(0, int(c.prof)):
				add_effect(o, {"name": "Emboldening Bond", "tag": "bonded", "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s forges an Emboldening Bond." % nm(c))
		"wild_shape":
			var fid: String = opts.get("form", "")
			var forms: Array = a.get("forms", [])
			if fid == "" and not forms.is_empty():
				fid = forms[-1].id
			if fid == "" or Data.monster(fid).is_empty():
				return false
			c.form = CombatantFactory.wild_shape_form(fid)
			add_effect(c, {"name": "Wild Shape", "tag": "wild_shape", "form_effect": true, "src": c.id, "rounds": 600 * max(1, c.class_levels.get("druid", 2) / 2), "tick_cid": c.id})
			log_line("%s transforms into a [b]%s[/b]!" % [nm(c), c.form.name])
			fx("burst", c.pos, c.pos, "#7fdc7f")
		"revert_form":
			end_wild_shape(c)
		"symbiotic_entity":
			grant_temp_hp(c, 4 * c.class_levels.get("druid", 2), "Symbiotic Entity")
			add_effect(c, {"name": "Symbiotic Entity", "tag": "symbiotic", "src": c.id, "rounds": 100, "tick_cid": c.id})
		"starry_archer", "starry_chalice", "starry_dragon":
			remove_effects_where(c, func(e): return e.get("tag", "") in ["starry_archer", "starry_chalice", "starry_dragon"])
			# Full of Stars (Stars 14th): resistance to bludgeoning, piercing and slashing damage in Starry Form.
			# The Dragon gives flight (20 ft) from 10th level (Twinkling Constellations).
			var sm: Dictionary = {"resist": ["bludgeoning", "piercing", "slashing"]} if c.features.has("full_of_stars") else {}
			if a.id == "starry_dragon" and c.features.has("twinkling_constellations"):
				sm.fly = 20
			add_effect(c, {"name": "Starry Form", "tag": a.id, "src": c.id, "rounds": 100, "tick_cid": c.id, "mods": sm})
			log_line("%s's body glows with starlight." % nm(c))
		"hexblades_curse":
			add_effect(t, {"name": "Hexblade's Curse", "tag": "hexblade_curse", "src": c.id, "rounds": 10, "tick_cid": c.id})
		"healing_light":
			var dice = mini(maxi(1, int(c.mods.cha)), res_left(c, "healing_light") + 1)
			var need2: int = t.max_hp - maxi(0, t.hp)
			var used = mini(dice, maxi(1, ceili(need2 / 3.5)))
			c.resources.healing_light.cur = maxi(0, res_left(c, "healing_light") + 1 - used)
			heal_creature(t, Dice.roll("%dd6" % used).total, c, "Healing Light")
		"fey_presence":
			for o in enemies_of(c):
				if dist(c, o) <= 10 and not saving_throw(o, "wis", best_spell_dc(c), c, {"magic": true, "cond": "frightened"}):
					add_effect(o, {"name": "Frightened", "cond": "frightened", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"bladesong":
			add_effect(c, {"name": "Bladesong", "tag": "bladesong", "src": c.id, "mods": {"ac": maxi(1, int(c.mods.int)), "speed": 10}, "rounds": 10, "tick_cid": c.id})
			sync_move(c)  # the +10 ft speed applies immediately through eff_speed()
			log_line("%s begins the Bladesong." % nm(c))
		"summon_wildfire_spirit":
			# Only one spirit at a time: a new summoning dismisses the old one.
			for o in all_combatants():
				if str(o.get("summoner", "")) == c.id and o.get("wildfire", false) and alive(o):
					_vanish(o, "  The old wildfire spirit gutters out.")
			var sp2: Dictionary = CombatantFactory.wildfire_spirit(new_id("s"), c)
			sp2.pos = cellp
			s.combatants[sp2.id] = sp2
			if s.in_combat:
				sp2.turn = new_turn(sp2)
				s.order.insert(mini(s.turn + 1, s.order.size()), sp2.id)
			log_line("%s calls up a [b]wildfire spirit[/b]!" % nm(c))
			fx("area", cellp, cellp, "#ff7a2f", [], "fire")
			var wdc := int(caster_entry(c, "druid").get("dc", 10))
			var burst: int = int(Dice.roll("2d6").total)
			for o in all_combatants():
				if o.id == sp2.id or not alive(o) or cheb(o.pos, cellp) > 2:
					continue
				if not saving_throw(o, "dex", wdc, c, {"dmg_type": "fire", "magic": true}):
					apply_damage(o, [{"amount": burst, "type": "fire"}], c, {"magic": true})
		"harness_divine_power":
			var hl2 := int(str(opts.get("slot_level", "1")))
			spend_res(c, "channel_divinity")
			c.slots_used[hl2 - 1] = int(c.slots_used[hl2 - 1]) - 1
			log_line("%s channels divine power into a level %d spell slot." % [nm(c), hl2])
		"wild_companion":
			var ffs := Data.spell("find_familiar")
			var fcb: Dictionary = ffs.get("combat", {})
			_sp_summon(c, ffs, fcb, [], {"opts": {"form": str(opts.get("form", "")), "spirit": "fey"}, "cell": cellp, "slot": 1, "upl": 0, "entry": {}})
			var hrs: int = maxi(1, int(c.class_levels.get("druid", 2)) / 2)
			for fam in companions_of(c, "familiar"):
				if str(fam.get("summon_group", "")) == "":
					fam.summon_group = new_id("g")
					add_effect(c, {"name": "Wild Companion (%s)" % fam.name, "tag": "summon_timer", "src": c.id, "spell": "find_familiar", "summon_group": fam.summon_group,
						"rounds": hrs * GameCalendar.HOUR, "tick_cid": c.id, "tick_on": "start"})
		"moon_heal":
			var ml := int(str(opts.get("slot_level", "0")))
			if ml <= 0:
				ml = lowest_slot(c, 1)
			spend_slot(c, ml)
			heal_creature(c, Dice.roll("%dd8" % ml).total, c, "Combat Wild Shape")
		"adjust_density":
			if not t.is_empty():
				var heavy: bool = str(opts.get("density", "halve")) == "double"
				end_concentration(c)
				start_concentration(c, "adjust_density", "Adjust Density")
				var mods: Dictionary = {"speed": -10, "save_adv": ["str"], "check_adv": ["str"]} if heavy else {"speed": 10, "save_dis": ["str"], "check_dis": ["str"]}
				add_effect(t, {"name": "Density: %s" % ("heavier" if heavy else "lighter"), "tag": "adjust_density", "src": c.id, "spell": "adjust_density", "conc": true, "rounds": 10, "tick_cid": c.id, "mods": mods})
				log_line("  %s's weight is %s." % [nm(t), "doubled: slower, and harder to move" if heavy else "halved: faster, but easier to shove"])
		"momentary_stasis":
			if t.sz > 2:
				log_line("  %s is too large." % nm(t))
			elif not saving_throw(t, "con", int(c.vals.int_dc), c, {"magic": true}):
				add_effect(t, {"name": "Momentary Stasis", "cond": "incapacitated", "src": c.id, "mods": {"speed_mult": 0}, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"eldritch_cannon":
			if res_left(c, "eldritch_cannon") > 0:
				spend_res(c, "eldritch_cannon")
			else:
				spend_slot(c, lowest_slot(c, 1))
			var kind: String = opts.get("cannon", "force_ballista")
			if not kind in CANNON_TYPES:
				kind = "force_ballista"
			var can = CombatantFactory.eldritch_cannon(new_id("s"), c, kind)
			can.pos = cellp if (in_bounds(cellp) and creature_at(cellp).is_empty() and not blocks_move(cellp)) else _free_cell_near(c.pos)
			s.combatants[can.id] = can
			if s.in_combat:
				can.turn = new_turn(can)
				s.order.insert(s.turn + 1, can.id)
			log_line("%s builds an [b]%s[/b]." % [nm(c), can.name])
		"defensive_field":
			grant_temp_hp(c, c.class_levels.get("artificer", 3), "Defensive Field")
		"breath_weapon":
			var br: Dictionary = c.breath
			var cells = area_cells(c, {"shape": br.shape, "size": int(br.get("size", 15))}, cellp, true)
			fx("area", c.pos, cellp, _dmg_color([{"type": br.type}]), cells, _dmg_sfx([{"type": br.type}]))
			log_line("%s exhales a blast of %s!" % [nm(c), br.type])
			var broll2: int = Dice.roll(c.vals.breath_dice).total
			for o in creatures_in_cells(cells, c.id):
				var ok2 = saving_throw(o, br.save, int(c.vals.breath_dc), c, {"dmg_type": str(br.type)})
				var dmg2: int = broll2
				apply_damage(o, [{"amount": dmg2 / 2 if ok2 else dmg2, "type": br.type}], c, {"magic": true})
		"healing_hands":
			heal_creature(t, int(c.level), c, "Healing Hands")
		"fey_step":
			if not teleport(c, cellp):
				log_line("  The destination is blocked.")
		"hidden_step":
			add_effect(c, {"name": "Hidden Step", "cond": "invisible", "breaks": true, "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
		"surge_blink":
			if not teleport(c, cellp):
				log_line("  The destination is blocked.")
		"hungry_jaws":
			if not t.is_empty():
				var hj: Dictionary = _attack_with(c, t, a.atk, {"bonus_attack": true})
				if hj.get("hit", false):
					grant_temp_hp(c, maxi(1, int(c.mods.get("con", 0))), "Hungry Jaws")
		"shell_defense":
			add_effect(c, {"name": "Shell Defense", "tag": "shell_defense", "cond": "prone", "src": c.id,
				"mods": {"ac": 4, "speed_mult": 0, "save_adv": ["str", "con"], "save_dis": ["dex"], "no_reactions": true}})
			sync_move(c)
			log_line("%s withdraws into its shell." % nm(c))
		"emerge_shell":
			remove_effects_where(c, func(e): return e.get("tag", "") == "shell_defense")
			sync_move(c)
			log_line("%s comes out of its shell." % nm(c))
		"grovel":
			add_effect(c, {"name": "Grovel, Cower, and Beg", "tag": "grovel", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s grovels, cowers and begs, distracting its foes!" % nm(c))
		"radiant_soul":
			add_effect(c, {"name": "Celestial Revelation", "tag": "radiant_soul", "src": c.id, "rounds": 10, "tick_cid": c.id})
		"planar_warrior":
			add_effect(t, {"name": "Planar Mark", "tag": "planar_mark", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
		"move_mark":
			var sp2 = Data.spell(c.conc.spell)
			_sp_hunters_mark(c, sp2, sp2.get("combat", {}), [t], {"dc": 0})
		_:
			if a.id.begins_with("rp:"):
				_run_repeat(c, str(a.eid), targets, cellp, opts)
				return true
			if a.id.begins_with("arcane_rec_"):
				var L2: int = a.slot_level
				# The once-a-day use is spent with the first slot recovered.
				if res_left(c, "arcane_recovery") > 0:
					spend_res(c, "arcane_recovery")
				c.slots_used[L2 - 1] = int(c.slots_used[L2 - 1]) - 1
				c.arcane_budget = int(c.get("arcane_budget", 0)) - L2
				log_line("%s uses Arcane Recovery to regain a level %d spell slot." % [nm(c), L2])
				return true
			if a.id.begins_with("fos_"):
				var L4: int = a.slot_level
				spend_slot(c, L4)
				var spr2: Dictionary = c.resources.sorcery_points
				var got: int = mini(L4, int(spr2.max) - int(spr2.cur))
				spr2.cur = int(spr2.cur) + got
				log_line("%s turns a level %d spell slot into %d sorcery point%s." % [nm(c), L4, got, "" if got == 1 else "s"])
				return true
			if a.id.begins_with("nature_rec_"):
				var L3: int = a.slot_level
				if res_left(c, "natural_recovery") > 0:
					spend_res(c, "natural_recovery")
				c.slots_used[L3 - 1] = int(c.slots_used[L3 - 1]) - 1
				c.nature_budget = int(c.get("nature_budget", 0)) - L3
				log_line("%s uses Natural Recovery to regain a level %d spell slot." % [nm(c), L3])
				return true
			if a.id.begins_with("fom_"):
				var L: int = a.slot_level
				if spend_res(c, "sorcery_points", int(a.sp_cost)):
					if L - 1 < c.slots_max.size() and int(c.slots_used[L - 1]) > 0:
						c.slots_used[L - 1] = int(c.slots_used[L - 1]) - 1
					else:
						while c.slots_max.size() < L:
							c.slots_max.append(0)
							c.slots_used.append(0)
						c.slots_max[L - 1] = int(c.slots_max[L - 1]) + 1
					log_line("%s forges a level %d spell slot from sorcery points." % [nm(c), L])
				return true
			log_line("%s uses %s." % [nm(c), a.name])
	return true

# ================================================================ subclass features (2026-11 audit)

## What a rage starts besides the rage itself: Form of the Beast's weapon, Storm Aura's first pulse, a Wild Surge.
func _on_rage_start(c: Dictionary, opts: Dictionary) -> void:
	c.ff_used = false
	var f: Dictionary = c.features
	if f.has("form_of_the_beast"):
		var kind := str(opts.get("beast", "bite"))
		if not kind in ["bite", "claws", "tail"]:
			kind = "bite"
		add_effect(c, {"name": "Form of the Beast (%s)" % kind.capitalize(), "tag": "beast_form", "kind": kind, "src": c.id, "rounds": 10, "tick_cid": c.id})
		log_line("  %s's body changes: %s!" % [nm(c), {"bite": "a fanged maw", "claws": "claws", "tail": "a lashing tail"}[kind]])
	if f.has("storm_aura"):
		_storm_aura(c, {})
	if f.has("wild_surge"):
		_wild_surge(c)
	if f.has("call_the_hunt"):
		_call_the_hunt(c)

## Call the Hunt (Path of the Beast 14th), when the rage starts (proficiency bonus times per long rest): up to CON
## mod willing allies within 30 ft (the nearest) gain +1d6 damage once on each of their turns while the rage lasts,
## and the barbarian gains 5 temporary HP for each.
func _call_the_hunt(c: Dictionary) -> void:
	if res_left(c, "call_the_hunt") <= 0:
		return
	var near: Array = allies_of(c, false).filter(func(o): return conscious(o) and o.has("pos") and dist(o, c) <= 30 and not o.get("echo", false))
	if near.is_empty() or not fix_use(c, "call_the_hunt", true, "%s rages. Call the Hunt: up to %d allies within 30 ft deal +1d6 damage once a turn, and you gain 5 temporary HP for each?" % [c.name, maxi(1, int(c.mods.get("con", 0)))]):
		return
	spend_res(c, "call_the_hunt")
	near.sort_custom(func(a, b): return dist(a, c) < dist(b, c))
	var n := 0
	for o in near.slice(0, maxi(1, int(c.mods.get("con", 0)))):
		remove_effects_where(o, func(e): return e.get("tag", "") == "call_the_hunt")
		add_effect(o, {"name": "Call the Hunt", "tag": "call_the_hunt", "src": c.id, "rounds": 10, "tick_cid": c.id})
		n += 1
	log_line("  %s calls the hunt: %d all%s join the frenzy." % [nm(c), n, "y" if n == 1 else "ies"])
	grant_temp_hp(c, 5 * n, "Call the Hunt")

## Storm Aura (Storm Herald 3rd), when the rage starts and as a bonus action while it lasts.
func _storm_aura(c: Dictionary, t: Dictionary) -> void:
	var env: String = str(c.choices.get("storm_aura", "desert"))
	var amt: int = int(c.vals.get("storm_aura", 2))
	match env:
		"desert":
			log_line("  Desert heat blasts from %s (Storm Aura)." % nm(c))
			for o in all_combatants():
				if o.id != c.id and alive(o) and o.hp > 0 and dist(o, c) <= 10 and hostile(c, o):
					apply_damage(o, [{"amount": amt, "type": "fire"}], c, {"magic": true})
		"sea":
			if t.is_empty():
				for o in enemies_of(c):
					if alive(o) and o.hp > 0 and dist(o, c) <= 10:
						t = o
						break
			if not t.is_empty():
				log_line("  Lightning leaps from %s to %s (Storm Aura)." % [nm(c), nm(t)])
				var ok := saving_throw(t, "dex", int(c.vals.get("con_dc", 10)), c, {"magic": true})
				var dmg: int = Dice.roll("%dd6" % int(c.vals.get("storm_aura_dice", 1))).total
				apply_damage(t, [{"amount": dmg / 2 if ok else dmg, "type": "lightning"}], c, {"magic": true})
		"tundra":
			log_line("  An icy wind shields %s's allies (Storm Aura)." % nm(c))
			for o in allies_of(c):
				if alive(o) and o.hp > 0 and dist(o, c) <= 10:
					grant_temp_hp(o, amt, "Storm Aura")
	# Raging Storm (Storm Herald 14th), tundra: each time the aura works, one creature in it (the healthiest enemy)
	# makes a STR save or its speed is 0 until the start of the barbarian's next turn.
	if env == "tundra" and c.features.has("raging_storm") and has_tag(c, "rage"):
		var frz: Dictionary = {}
		for o in enemies_of(c):
			if alive(o) and int(o.hp) > 0 and dist(o, c) <= 10 and (frz.is_empty() or int(o.hp) > int(frz.hp)):
				frz = o
		if not frz.is_empty():
			log_line("  Frost grips %s's feet (Raging Storm)." % nm(frz))
			if not saving_throw(frz, "str", int(c.vals.get("con_dc", 10)), c, {"magic": true}):
				add_effect(frz, {"name": "Frozen in Place", "src": c.id, "mods": {"speed_mult": 0}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})

## Wild Surge (Wild Magic barbarian 3rd): a d8 on the Wild Magic table when the rage starts.
## The eight Wild Magic table rows (TCoE p.25), for Controlled Surge's choice; SURGE_PICK is the order an automatic
## barbarian prefers them in.
const SURGE_NAMES := {1: "1: Shadowy Tendrils (necrotic burst, temporary HP)", 2: "2: Teleport (bonus action, 30 ft)", 3: "3: Intangible Spirit (bonus action force burst)",
	4: "4: Force Weapon (+1d6 force on melee hits)", 5: "5: Retribution (1d6 force to whoever hits you)", 6: "6: Protective Lights (+1 AC)",
	7: "7: Flowers and Vines (difficult ground for enemies)", 8: "8: Bolt of Light (bonus action radiant, blinds)"}
const SURGE_PICK := [4, 1, 8, 3, 5, 6, 2, 7]

func _wild_surge(c: Dictionary) -> void:
	var r: int = Dice.d(8)
	# Controlled Surge (Wild Magic 14th): roll twice and take either; a double lets the barbarian pick any row.
	if c.get("features", {}).has("controlled_surge"):
		var r2: int = Dice.d(8)
		var rows: Array = range(1, 9) if r == r2 else ([r, r2] if r < r2 else [r2, r])
		var auto_r: int = r
		for p in SURGE_PICK:
			if p in rows:
				auto_r = p
				break
		var picked: int = fix_pick(c, "controlled_surge", rows.map(func(x): return [SURGE_NAMES[x], x]), auto_r,
			"%s's Wild Surge rolled %s. Which effect (Controlled Surge)?" % [c.name, ("a double %d: any effect" % r) if r == r2 else ("%d and %d" % [r, r2])])
		r = picked if picked in rows else auto_r
		log_line("  %s shapes the surge (Controlled Surge: %s)." % [nm(c), "double, any effect" if r == r2 else "%d or %d" % [rows[0], rows[-1]]])
	remove_effects_where(c, func(e): return e.get("tag", "") == "wild_surge")
	var e := {"name": "Wild Surge (%d)" % r, "tag": "wild_surge", "roll": r, "src": c.id, "rounds": 10, "tick_cid": c.id}
	log_line("  [color=#c8a0ff]Wild magic surges from %s (%d)![/color]" % [nm(c), r])
	match r:
		1:
			log_line("  Shadowy tendrils lash out.")
			for o in enemies_of(c):
				if alive(o) and o.hp > 0 and dist(o, c) <= 30:
					if not saving_throw(o, "con", int(c.vals.get("con_dc", 10)), c, {"magic": true}):
						apply_damage(o, [{"amount": Dice.d(12), "type": "necrotic"}], c, {"magic": true})
			grant_temp_hp(c, Dice.d(12), "Wild Surge")
		4:
			e.name = "Wild Surge: Force Weapon"
			e.mods = {"extra_damage": {"dice": "1d6", "type": "force"}}
			e.melee_only = true
		5:
			e.name = "Wild Surge: Retribution"
			e.retaliate = {"dice": "1d6", "type": "force"}
		6:
			e.name = "Wild Surge: Protective Lights"
			e.mods = {"ac": 1}
		7:
			e.name = "Wild Surge: Flowers and Vines"
			e.aura = {"radius": 15, "difficult": true, "enemies_only": true}
	add_effect(c, e)
	if r in [3, 8]:
		var tgt := {}
		for o in enemies_of(c):
			if alive(o) and o.hp > 0 and dist(o, c) <= 30:
				tgt = o
				break
		if not tgt.is_empty():
			_surge_strike(c, tgt, r)

## Unstable Backlash (Wild Magic barbarian 10th): taking damage or failing a save while raging, the barbarian can use
## its reaction to roll a new Wild Surge in place of the one it has. Automatic: unless the current surge is a lasting
## strong one (Force Weapon, Retribution).
func _unstable_backlash(c: Dictionary, why: String) -> void:
	if not fix_ready(c, "unstable_backlash") or not alive(c) or int(c.hp) <= 0 or is_incapacitated(c):
		return
	var cur := 0
	for e in c.get("effects", []):
		if e.get("tag", "") == "wild_surge":
			cur = int(e.get("roll", 0))
	if fix_use(c, "unstable_backlash", not cur in [4, 5], "%s %s while raging. Use your reaction to roll a new Wild Surge (Unstable Backlash)?" % [c.name, why]):
		use_reaction(c)
		log_line("  Wild magic lashes out of %s (Unstable Backlash)!" % nm(c))
		_wild_surge(c)

func _surge_strike(c: Dictionary, t: Dictionary, r: int) -> void:
	var dc: int = int(c.vals.get("con_dc", 10))
	if r == 8:
		if not saving_throw(t, "con", dc, c, {"magic": true}):
			apply_damage(t, [{"amount": Dice.d(6), "type": "radiant"}], c, {"magic": true})
			if alive(t):
				add_effect(t, {"name": "Bolt of Light", "cond": "blinded", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
	else:
		for o in all_combatants():
			if alive(o) and o.hp > 0 and dist(o, t) <= 5 and o.id != c.id:
				if not saving_throw(o, "dex", dc, c, {"magic": true}):
					apply_damage(o, [{"amount": Dice.d(6), "type": "force"}], c, {"magic": true})

# ================================================================ Wild Magic Surge (Wild Magic sorcerer 1st, PHB p.103-104)

## After a sorcerer spell of 1st level or higher: a d20, and on a 1 a roll on the Wild Magic Surge table. (The PHB
## lets the DM call for the d20; the game always rolls it.) Tides of Chaos spent: the surge happens anyway, and
## Tides of Chaos comes back.
func _surge_check(c: Dictionary, a: Dictionary, sp: Dictionary) -> void:
	if not c.get("features", {}).has("wild_magic_surge") or str(a.get("class", "")) != "sorcerer" or int(sp.get("level", 0)) < 1:
		return
	if a.get("surge", false) or c.get("_surging", false) or not alive(c):
		return
	var tides: bool = c.get("features", {}).has("tides_of_chaos") and c.resources.has("tides_of_chaos") and res_left(c, "tides_of_chaos") <= 0
	if tides:
		c.resources.tides_of_chaos.cur = int(c.resources.tides_of_chaos.max)
		log_line("  [color=#c8a0ff]Chaos answers %s's spell, and Tides of Chaos returns.[/color]" % nm(c))
	else:
		var d: int = Dice.d(20)
		dice_event(c.id, "Wild Magic (d20)", [d], 0, d, "SURGE" if d == 1 else "")
		if d != 1:
			return
	wild_magic_surge(c, _surge_d100(c))

## How good each pair of rows on the Wild Magic Surge table is for the sorcerer (for an automatic Controlled Chaos
## pick): 0 = the "Chaos Storm" row (01-02) ... 49 = "regain every sorcery point" (99-00).
const SURGE_RANK := [-2, 3, 0, -8, 6, 0, -6, 7, 0, -1, 5, 0, 1, 7, 1, -4, 7, 0, 0, 4, -6, 4, -2, 0, -5, 6, 0, 0, 0, 6,
	0, -1, 8, -4, 1, 8, -1, 2, -7, 0, 9, 2, 6, 1, 7, 3, 1, -6, 0, 9]

## The d100 for a Wild Magic Surge. Controlled Chaos (Wild Magic 14th): roll twice and use either.
func _surge_d100(c: Dictionary) -> int:
	var r1: int = Dice.d(100)
	if not c.get("features", {}).has("controlled_chaos"):
		return r1
	var r2: int = Dice.d(100)
	if r1 == r2:
		return r1
	var rk = func(r: int) -> int: return int(SURGE_RANK[clampi((r - 1) / 2, 0, 49)])
	var auto_r: int = r1 if rk.call(r1) >= rk.call(r2) else r2
	var lab = func(r: int) -> String: return "%02d (%s)" % [r % 100, "helps" if rk.call(r) > 0 else ("hurts" if rk.call(r) < 0 else "harmless")]
	var pick: int = fix_pick(c, "controlled_chaos", [[lab.call(r1), r1], [lab.call(r2), r2]], auto_r,
		"%s's Wild Magic Surge rolled %02d and %02d. Which one happens (Controlled Chaos)?" % [c.name, r1 % 100, r2 % 100])
	var got: int = pick if pick in [r1, r2] else auto_r
	log_line("  %s bends the chaos (Controlled Chaos: %02d or %02d, takes %02d)." % [nm(c), r1 % 100, r2 % 100, got % 100])
	return got

## One roll on the Wild Magic Surge table (1-100; 100 counts as "00").
func wild_magic_surge(c: Dictionary, roll: int, nested := false) -> void:
	c._surging = true
	var r: int = (roll - 1) / 2   # 0..49: the table's rows come in pairs
	log_line("  [color=#c8a0ff]✦ Wild Magic Surge (%02d)![/color]" % (roll % 100))
	var me := func(name: String, extra := {}) -> void:
		var e := {"name": "Surge: " + name, "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"}
		e.merge(extra, true)
		add_effect(c, e)
	var near: Array = all_combatants().filter(func(o): return o.id != c.id and alive(o) and int(o.hp) > 0)
	near.sort_custom(func(x, y): return dist(c, x) < dist(c, y))
	match r:
		0:
			log_line("  For the next minute %s rolls on this table at the start of each turn." % nm(c))
			me.call("Chaos Storm", {"tag": "surge_each_turn"})
		1:
			log_line("  %s can see invisible creatures for the next minute." % nm(c))
			me.call("See Invisible", {"mods": {"see_invisible": true}})
		2:
			log_line("  A modron appears beside %s, looks around, and vanishes a minute later." % nm(c))
		3:
			_surge_cast(c, "fireball", 3, [], c.pos)
		4:
			var foes: Array = near.filter(func(o): return hostile(c, o) and dist(c, o) <= 120)
			if foes.is_empty():
				log_line("  Seven darts of force fly off at nothing.")
			else:
				_surge_cast(c, "magic_missile", 5, foes.slice(0, 7), foes[0].pos)
		5:
			log_line("  %s's height changes by %d inches." % [nm(c), Dice.d(10) * (1 if Dice.d(2) == 1 else -1)])
		6:
			_surge_cast(c, "confusion", 4, [], c.pos)
		7:
			log_line("  %s will regain 5 hit points at the start of each turn for a minute." % nm(c))
			me.call("Regeneration", {"tag": "surge_regen"})
		8:
			log_line("  %s grows a long beard of feathers (it explodes if they sneeze)." % nm(c))
		9:
			_surge_cast(c, "grease", 1, [], c.pos)
		10:
			log_line("  The next spell %s casts in the next minute that calls for a save is resisted at disadvantage." % nm(c))
			me.call("Unstable Magic", {"tag": "surge_save_dis"})
		11:
			log_line("  %s's skin turns a vibrant blue." % nm(c))
		12:
			log_line("  A third eye opens on %s's forehead: advantage on Perception relying on sight for a minute." % nm(c))
			me.call("Third Eye", {"tag": "surge_eye"})
		13:
			log_line("  For a minute, %s's spells with a casting time of 1 action take a bonus action." % nm(c))
			me.call("Quickened Magic", {"tag": "surge_quick"})
		14:
			_surge_teleport(c, 60)
		15:
			log_line("  %s is pulled into the Astral Plane until the end of their next turn." % nm(c))
			add_effect(c, {"name": "Surge: Astral Plane", "pocket": "astral:" + c.id, "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		16:
			log_line("  The next damaging spell %s casts in the next minute deals maximum damage." % nm(c))
			me.call("Maximized Magic", {"tag": "surge_maximize"})
		17:
			log_line("  %s ages %d years." % [nm(c), Dice.d(10) * (1 if Dice.d(2) == 1 else -1)])
		18:
			log_line("  %d flumphs appear around %s, frightened of everyone; they vanish a minute later." % [Dice.d(6), nm(c)])
		19:
			heal_creature(c, Dice.roll("2d10").total, c, "Wild Magic Surge")
		20:
			log_line("  %s turns into a potted plant until the start of their next turn." % nm(c))
			add_effect(c, {"name": "Surge: Potted Plant", "cond": "incapacitated", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start",
				"mods": {"speed_mult": 0, "vulnerable": ["acid", "bludgeoning", "cold", "fire", "force", "lightning", "necrotic", "piercing", "poison", "psychic", "radiant", "slashing", "thunder"]}})
			sync_move(c)
		21:
			log_line("  For a minute %s can teleport up to 20 ft as a bonus action on each turn." % nm(c))
			me.call("Blink Step", {"tag": "surge_teleport"})
		22:
			_surge_cast(c, "levitate", 2, [c], c.pos)
		23:
			log_line("  A unicorn appears beside %s, then vanishes a minute later." % nm(c))
		24:
			log_line("  %s can't speak for a minute (no spells with a verbal component); pink bubbles float out instead." % nm(c))
			me.call("Mute", {"tag": "surge_mute"})
		25:
			log_line("  A spectral shield hovers near %s: +2 AC and immunity to Magic Missile for a minute." % nm(c))
			me.call("Spectral Shield", {"tag": "surge_shield", "mods": {"ac": 2}})
		26:
			log_line("  %s is immune to being drunk for %d days." % [nm(c), Dice.roll("5d6").total])
		27:
			log_line("  %s's hair falls out; it grows back in 24 hours." % nm(c))
		28:
			log_line("  For a minute any flammable object %s touches that isn't worn or carried bursts into flame." % nm(c))
		29:
			var got := false
			for i in c.slots_max.size():
				if int(c.slots_used[i]) > 0:
					c.slots_used[i] = int(c.slots_used[i]) - 1
					log_line("  %s regains a level %d spell slot." % [nm(c), i + 1])
					got = true
					break
			if not got and int(c.get("pact_used", 0)) > 0:
				c.pact_used = int(c.pact_used) - 1
				log_line("  %s regains a pact slot." % nm(c))
				got = true
			if not got:
				log_line("  (No spell slot was spent.)")
		30:
			log_line("  For a minute %s must shout when speaking." % nm(c))
		31:
			_surge_cast(c, "fog_cloud", 1, [], c.pos)
		32:
			var hit: Array = near.filter(func(o): return hostile(c, o) and dist(c, o) <= 30).slice(0, 3)
			for o in hit:
				fx("bolt", c.pos, o.pos, "#9fd4ff")
				apply_damage(o, [{"amount": Dice.roll("4d10").total, "type": "lightning"}], c, {"magic": true})
			if hit.is_empty():
				log_line("  Lightning crackles around %s and strikes nothing." % nm(c))
		33:
			if not near.is_empty():
				log_line("  %s is frightened by %s." % [nm(c), nm(near[0])])
				add_effect(c, {"name": "Surge: Frightened", "cond": "frightened", "src": near[0].id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		34:
			log_line("  Every creature within 30 ft of %s turns invisible for a minute." % nm(c))
			for o in near.filter(func(o): return dist(c, o) <= 30):
				add_effect(o, {"name": "Surge: Invisible", "cond": "invisible", "breaks": true, "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
		35:
			log_line("  %s resists all damage for a minute." % nm(c))
			me.call("Resilience", {"mods": {"resist": ["acid", "bludgeoning", "cold", "fire", "force", "lightning", "necrotic", "piercing", "poison", "psychic", "radiant", "slashing", "thunder"]}})
		36:
			var pool: Array = near.filter(func(o): return dist(c, o) <= 60)
			if not pool.is_empty():
				var v: Dictionary = pool[Dice.d(pool.size()) - 1]
				log_line("  %s is poisoned for hours." % nm(v))
				add_effect(v, {"name": "Surge: Poisoned", "cond": "poisoned", "src": c.id, "rounds": Dice.d(4) * 600, "tick_cid": v.id, "tick_on": "start"})
		37:
			log_line("  %s glows with bright light; a creature ending its turn within 5 ft is blinded until the end of its next turn." % nm(c))
			me.call("Glow", {"tag": "surge_glow"})
		38:
			if saving_throw(c, "wis", int(caster_entry(c, "sorcerer").get("dc", 13)), c, {"spell": true}):
				log_line("  %s shrugs off their own Polymorph." % nm(c))
			else:
				var mid: String = "sheep" if Data.monsters.has("sheep") else ("goat" if Data.monsters.has("goat") else ("cat" if Data.monsters.has("cat") else "giant_rat"))
				var form: Dictionary = CombatantFactory.wild_shape_form(mid)
				form.name = "Sheep"
				end_concentration(c, true)
				c.form = form
				start_concentration(c, "polymorph", "Polymorph")
				add_effect(c, {"name": "Polymorphed (Sheep)", "tag": "wild_shape", "form_effect": true, "src": c.id, "spell": "polymorph", "conc": true, "rounds": 600, "tick_cid": c.id})
				log_line("  %s turns into a sheep!" % nm(c))
		39:
			log_line("  Illusory butterflies and petals flutter around %s for a minute." % nm(c))
		40:
			if s.in_combat and c.has("turn"):
				c.turn.action = int(c.turn.get("action", 0)) + 1
				log_line("  %s can take one more action right away." % nm(c))
		41:
			var sum := 0
			for o in near.filter(func(o): return dist(c, o) <= 30):
				sum += apply_damage(o, [{"amount": Dice.d(10), "type": "necrotic"}], c, {"magic": true})
			if sum > 0:
				heal_creature(c, sum, c, "Wild Magic Surge")
		42:
			_surge_cast(c, "mirror_image", 2, [c], c.pos)
		43:
			var fl: Array = near.filter(func(o): return dist(c, o) <= 60)
			if not fl.is_empty():
				_surge_cast(c, "fly", 3, [fl[Dice.d(fl.size()) - 1]], c.pos)
		44:
			log_line("  %s turns invisible for a minute." % nm(c))
			add_effect(c, {"name": "Surge: Invisible", "cond": "invisible", "breaks": true, "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
		45:
			log_line("  If %s dies within the next minute, they come back to life as if by Reincarnate." % nm(c))
			me.call("Second Life", {"tag": "surge_reincarnate"})
		46:
			log_line("  %s grows one size larger for a minute." % nm(c))
			me.call("Enlarged", {"tag": "surge_large"})
		47:
			log_line("  %s and every creature within 30 ft become vulnerable to piercing damage for a minute." % nm(c))
			for o in [c] + near.filter(func(o): return dist(c, o) <= 30):
				add_effect(o, {"name": "Surge: Piercing Vulnerability", "src": c.id, "mods": {"vulnerable": ["piercing"]}, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
		48:
			log_line("  Faint ethereal music surrounds %s for a minute." % nm(c))
		_:
			if c.resources.has("sorcery_points"):
				c.resources.sorcery_points.cur = int(c.resources.sorcery_points.max)
				log_line("  %s regains every sorcery point." % nm(c))
	c._surging = false

## A spell the surge casts for free (no slot, no action), as the sorcerer.
func _surge_cast(c: Dictionary, sid: String, slot: int, targets: Array, cellp: Vector2i) -> void:
	var e: Dictionary = caster_entry(c, "sorcerer")
	var a: Dictionary = _spell_action(c, e, sid)
	a.cost = "free"
	a.base_cost = "free"
	a.slots = [slot]
	a.innate = false
	a.surge = true
	a.class = "sorcerer"
	_cast(c, a, targets, cellp, {"slot": slot})

## Teleport `c` up to `ft` feet to the open space farthest from its enemies (the surge's own pick).
func _surge_teleport(c: Dictionary, ft: int) -> void:
	var best: Vector2i = c.pos
	var best_score := -1
	var r: int = ft / 5
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var p: Vector2i = c.pos + Vector2i(dx, dy)
			if not in_bounds(p) or blocks_move(p) or not creature_at(p, c.id).is_empty() or not los_cells(c.pos, p):
				continue
			var score := 999
			for o in enemies_of(c):
				if alive(o):
					score = mini(score, cheb(o.pos, p))
			if score > best_score:
				best_score = score
				best = p
	if best != c.pos and teleport(c, best):
		log_line("  %s vanishes and reappears up to %d ft away." % [nm(c), ft])

## The caster's spectral tentacle (Tentacle of the Deeps), or {} when none is out.
func _tentacle_of(c: Dictionary) -> Dictionary:
	for e in c.get("effects", []):
		if e.get("tag", "") == "tentacle":
			return e
	return {}

## A dim or dark destination for Shadow Step / Shadow Walk.
func _dark_spot(p: Vector2i) -> bool:
	return in_bounds(p) and Lighting.level_at(self, p) != Lighting.BRIGHT

## Checks before anything is spent. Returns false (and logs why) to refuse.
func _subclass_feature_ok(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> bool:
	var no = func(why: String) -> bool:
		log_line("[color=#888]%s[/color]" % why)
		return false
	var asw: String = _art_sorc_ok(c, a, t, cellp, opts)
	if asw != "":
		return no.call(asw)
	var dmw: String = _druid_monk_ok(c, a, t, cellp, opts)
	if dmw != "":
		return no.call(dmw)
	var wlw: String = _warlock_ok(c, a, t, cellp, opts)
	if wlw != "":
		return no.call(wlw)
	match a.id:
		"intimidating_presence", "hypnotic_gaze", "unsettling_words", "surge_spirit", "surge_bolt":
			if t.is_empty() or not alive(t) or t.id == c.id:
				return no.call("Pick a creature.")
			if a.id == "hypnotic_gaze" and not can_see(t, c):
				return no.call("%s must be able to see you." % t.name)
		"shadow_step", "shadow_walk":
			if not _dark_spot(cellp) or not creature_at(cellp, c.id).is_empty() or blocks_move(cellp):
				return no.call("Pick an open space in dim light or darkness.")
		"surge_teleport", "misty_wanderer", "tempestuous_magic", "warping_implosion":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp, c.id).is_empty():
				return no.call("Pick an open space.")
		"benign_transposition":
			var who := creature_at(cellp, c.id)
			if not in_bounds(cellp) or blocks_move(cellp) or (not who.is_empty() and (hostile(c, who) or size_rank(who) > 2)):
				return no.call("Pick an open space or a willing Small or Medium ally.")
		"tentacle_strike":
			var tent: Dictionary = _tentacle_of(c)
			if t.is_empty() or not alive(t) or tent.is_empty() or cheb(tent.pos, t.pos) * 5 > 40:
				return no.call("Pick a creature the tentacle can reach (within 40 ft of it: 30 ft of movement and 10 ft of reach).")
		"psychic_veil":
			if res_left(c, "psi_dice") <= 0 and c.get("veil_used", false):
				return no.call("Psychic Veil needs a long rest or a Psionic Energy die.")
		"quivering_palm_end":
			var q := C(str(a.get("qp_target", "")))
			if q.is_empty() or not alive(q) or str(q.get("qp_by", "")) != c.id:
				return no.call("The vibrations have faded.")
		"manifest_echo":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp).is_empty() or dist_to_cell(c, cellp) > 15:
				return no.call("Pick an open space within 15 ft.")
		"move_echo":
			var me: Dictionary = echo_of(c, cellp)
			if me.is_empty() or cheb(me.pos, cellp) * 5 > 30 or not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp, me.id).is_empty():
				return no.call("Pick an open space within 30 ft of your echo.")
		"swap_echo", "dismiss_echo":
			if _echo_at(c, cellp).is_empty():
				return no.call("Pick your echo's space.")
			if a.id == "swap_echo" and s.in_combat and move_left(c) < 15:
				return no.call("Swapping places costs 15 ft of movement.")
		"arcane_charge":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp, c.id).is_empty() or cellp == c.pos:
				return no.call("Pick an open space.")
		"unleash_incarnation":
			if not _echo_reach_ok(c, t, a.atk):
				return no.call("Pick a creature within reach of your echo.")
		"psychic_teleport", "distant_step":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp, c.id).is_empty() or cellp == c.pos or not los_cells(c.pos, cellp):
				return no.call("Pick an open space you can see.")
		"versatile_trickster", "panache", "sudden_strike":
			if t.is_empty() or not alive(t) or t.id == c.id:
				return no.call("Pick a creature.")
		"command_undead":
			if t.is_empty() or not alive(t) or t.id == c.id or str(t.get("type", "")) != "undead":
				return no.call("Pick an undead creature.")
			if not hostile(c, t):
				return no.call("%s already obeys your side." % t.name)
			if not can_see(c, t):
				return no.call("You must be able to see it.")
		"minor_conjuration":
			if not minor_conjuration_items().any(func(row): return str(row[0]) == str(opts.get("item", ""))):
				return no.call("Pick an object to conjure.")
		"performance_of_creation", "creative_crescendo":
			if not creation_items(c, a.id == "creative_crescendo" or c.features.has("creative_crescendo")).any(func(row): return str(row[0]) == str(opts.get("item", ""))):
				return no.call("Pick an item to create.")
			if a.id == "creative_crescendo" and int(c.get("crescendo_left", 0)) <= 0:
				return no.call("The performance is over.")
		"bolstering_magic":
			if t.is_empty() or not alive(t) or (t.id != c.id and hostile(c, t)):
				return no.call("Touch a willing creature.")
			if str(opts.get("mode", "bolster")) == "slot":
				if t.get("bolster_slot", false):
					return no.call("%s has already had a spell slot back from Bolstering Magic since its last long rest." % t.name)
				if spent_slot_up_to(t, 3) <= 0:
					return no.call("%s has no expended spell slot of 3rd level or lower." % t.name)
		"words_of_terror", "shadow_lore":
			if t.is_empty() or not alive(t) or t.id == c.id:
				return no.call("Pick a creature.")
			if a.id == "words_of_terror" and str(t.get("type", "humanoid")) != "humanoid":
				return no.call("Words of Terror only works on a humanoid.")
		"animating_performance":
			if cellp.x < 0 or (c.has("pos") and maxi(absi(cellp.x - c.pos.x), absi(cellp.y - c.pos.y)) * 5 > 30):
				return no.call("Pick a spot within 30 ft.")
		"shapechanger":
			var sm: Dictionary = Data.monster(str(opts.get("form", "")))
			if sm.is_empty() or str(sm.get("type", "")) != "beast" or float(sm.get("cr", 0)) > 1.0:
				return no.call("Pick a beast of challenge rating 1 or lower.")
		"mt_panacea":
			if t.is_empty() or not alive(t):
				return no.call("Pick a creature to touch.")
		"mt_restore_life":
			if t.is_empty() or not t.get("death", {}).get("dead", false):
				return no.call("Pick a dead creature to touch.")
			if str(t.get("type", "")) == "undead":
				return no.call("The dead can be raised; the undead can't.")
		"manifest_mind":
			if not in_bounds(cellp) or blocks_move(cellp) or not creature_at(cellp).is_empty() or dist_to_cell(c, cellp) > 60:
				return no.call("Pick an open space within 60 ft.")
			if res_left(c, "manifest_mind") <= 0 and lowest_slot(c, 1) <= 0:
				return no.call("Manifest Mind needs a long rest or a spell slot.")
		"move_mind":
			var mm: Dictionary = manifest_mind_of(c)
			if mm.is_empty() or not in_bounds(cellp) or blocks_move(cellp) or cheb(mm.pos, cellp) * 5 > 30:
				return no.call("Pick an open space within 30 ft of the spectral mind.")
			if not los_cells(c.pos, cellp) and not los_cells(mm.pos, cellp):
				return no.call("Neither you nor the spectral mind can see that space.")
		"event_horizon":
			if res_left(c, "event_horizon") <= 0 and lowest_slot(c, 3) <= 0:
				return no.call("Event Horizon needs a long rest or a spell slot of 3rd level or higher.")
	if a.id.begins_with("bead_give:"):
		if t.is_empty() or t.id == c.id or not alive(t) or int(t.hp) <= 0 or hostile(c, t):
			return no.call("Hand the bead to a creature at your side.")
		if not c.effects.any(func(e): return str(e.get("eid", "")) == str(a.get("eid", "")) and e.get("tag", "") == "abeyance_bead"):
			return no.call("The bead is gone.")
	return true

## Runs a subclass action (resources and action cost already paid). Returns false when it isn't one of these.
func _subclass_feature(c: Dictionary, a: Dictionary, t: Dictionary, targets: Array, cellp: Vector2i, opts: Dictionary) -> bool:
	if _bard_barb_feature(c, a, t, cellp, opts):
		return true
	if _art_sorc_feature(c, a, t, cellp, opts):
		return true
	if _druid_monk_feature(c, a, t, targets, cellp, opts):
		return true
	if _warlock_feature(c, a, t, targets, cellp, opts):
		return true
	match a.id:
		"tentacle_of_the_deeps", "tentacle_strike":
			if a.id == "tentacle_of_the_deeps":
				remove_effects_where(c, func(e): return e.get("tag", "") == "tentacle")
				add_effect(c, {"name": "Tentacle of the Deeps", "tag": "tentacle", "pos": t.pos, "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
				log_line("%s calls up a spectral tentacle beside %s." % [nm(c), nm(t)])
			else:
				_tentacle_of(c).pos = t.pos
				log_line("%s's tentacle surges toward %s." % [nm(c), nm(t)])
			var e: Dictionary = caster_entry(c, "warlock")
			var ta := {"id": "tentacle", "name": "Spectral Tentacle", "melee": true, "to_hit": int(e.get("attack", int(c.prof) + int(c.mods.get("cha", 0)))),
				"damage": [{"dice": "2d8" if int(c.class_levels.get("warlock", 1)) >= 10 else "1d8", "type": "cold"}], "reach": 10, "range": 0, "long_range": 0,
				"props": [], "magic": true, "spell_attack": true}
			var hit: Dictionary = _attack_with(c, t, ta, {"bonus_attack": true})
			if hit.get("hit", false) and alive(t):
				add_effect(t, {"name": "Tentacle Chill", "src": c.id, "mods": {"speed": -10}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
			return true
		"intimidating_presence":
			log_line("%s glowers at %s (Intimidating Presence)." % [nm(c), nm(t)])
			if not saving_throw(t, "wis", int(c.vals.get("cha_dc", 10)), c, {"cond": "frightened"}):
				add_effect(t, {"name": "Intimidated", "cond": "frightened", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"zealous_presence":
			log_line("%s lets out a battle cry (Zealous Presence)!" % nm(c))
			var n := 0
			for o in allies_of(c):
				if n >= 10 or not alive(o) or o.hp <= 0 or dist(o, c) > 60:
					continue
				add_effect(o, {"name": "Zealous Presence", "src": c.id, "mods": {"advantage_attack": true, "save_adv": Data.ABILITIES.duplicate()}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
				n += 1
		"storm_aura":
			_storm_aura(c, t)
		"surge_teleport":
			teleport(c, cellp)
			log_line("%s blinks across the battlefield (Wild Surge)." % nm(c))
		"surge_spirit", "surge_bolt":
			_surge_strike(c, t, 3 if a.id == "surge_spirit" else 8)
		"stillness_of_mind":
			remove_effects_where(c, func(e): return e.get("cond", "") in ["charmed", "frightened"])
			log_line("%s calms the mind (Stillness of Mind)." % nm(c))
		"empty_body":
			var res_all: Array = Data.DAMAGE_TYPES.duplicate()
			res_all.erase("force")
			add_effect(c, {"name": "Empty Body", "tag": "empty_body", "cond": "invisible", "src": c.id, "mods": {"resist": res_all}, "rounds": 10, "tick_cid": c.id})
			log_line("%s fades from sight (Empty Body)." % nm(c))
		"wholeness_of_body":
			heal_creature(c, 3 * int(c.class_levels.get("monk", 6)), c, "Wholeness of Body")
		"quivering_palm_end":
			var q := C(str(a.qp_target))
			q.erase("qp_by")
			log_line("%s ends the vibrations in %s (Quivering Palm)!" % [nm(c), nm(q)])
			if saving_throw(q, "con", int(c.vals.ki_dc), c, {}):
				apply_damage(q, [{"amount": Dice.roll("10d10").total, "type": "necrotic"}], c, {"magic": true})
			else:
				log_line("  %s's heart stops." % nm(q))
				apply_damage(q, [{"amount": int(q.hp) + int(q.temp_hp), "type": "necrotic"}], c, {"magic": true, "ignore_resist": "necrotic"})
				if alive(q) and q.hp > 0:
					q.hp = 0
					_on_zero(q, c, 0, {}, true)
		"shadow_step":
			teleport(c, cellp)
			add_effect(c, {"name": "Shadow Step", "src": c.id, "mods": {"advantage_attack": true}, "one_own_attack": true, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s steps from shadow to shadow." % nm(c))
		"astral_arms":
			add_effect(c, {"name": "Arms of the Astral Self", "tag": "astral_arms", "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s summons spectral arms (Arms of the Astral Self)." % nm(c))
			for o in enemies_of(c):
				if alive(o) and o.hp > 0 and dist(o, c) <= 10:
					if not saving_throw(o, "dex", int(c.vals.ki_dc), c, {"magic": true}):
						apply_damage(o, [{"amount": Dice.roll("2d%d" % int(c.vals.martial_die)).total, "type": "force"}], c, {"magic": true})
		"kensei_shot":
			add_effect(c, {"name": "Kensei's Shot", "tag": "kensei_shot", "src": c.id, "mods": {"extra_damage": {"dice": "1d4", "type": "piercing"}}, "ranged_only": true, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
		"searing_sunburst":
			log_line("%s hurls a searing sunburst." % nm(c))
			fx("burst", cellp, cellp, "#fff2a8", [], "holy")
			for o in creatures_in_cells(area_cells(c, {"shape": "sphere", "size": 20}, cellp, false)):
				if alive(o) and o.hp > 0 and o.id != c.id:
					if not saving_throw(o, "con", int(c.vals.ki_dc), c, {"magic": true}):
						apply_damage(o, [{"amount": Dice.roll("2d6").total, "type": "radiant"}], c, {"magic": true})
		"psychic_veil":
			if c.get("veil_used", false):
				spend_res(c, "psi_dice")
			c.veil_used = true
			add_effect(c, {"name": "Psychic Veil", "cond": "invisible", "breaks": true, "end_on_damage": false, "src": c.id, "rounds": 600, "tick_cid": c.id})
			log_line("%s vanishes behind a psychic veil." % nm(c))
		"whirlwind_attack":
			log_line("%s spins into a Whirlwind Attack!" % nm(c))
			for o in enemies_of(c):
				if alive(o) and o.hp > 0 and dist(o, c) <= int(a.multi_atk.get("reach", 5)):
					_attack_with(c, o, a.multi_atk, {"bonus_attack": true})
		"volley":
			log_line("%s looses a Volley!" % nm(c))
			for o in creatures_in_cells(area_cells(c, {"shape": "sphere", "size": 10}, cellp, false)):
				if alive(o) and o.hp > 0 and hostile(c, o):
					_attack_with(c, o, a.multi_atk, {"bonus_attack": true})
		"writhing_tide":
			add_effect(c, {"name": "Writhing Tide", "tag": "writhing_tide", "src": c.id, "mods": {"fly": 10}, "rounds": 10, "tick_cid": c.id})
		"primeval_awareness":
			_primeval_awareness(c)
		"tireless":
			var thp: int = maxi(1, Dice.d(8) + int(c.mods.get("wis", 0)))
			if thp > int(c.get("temp_hp", 0)):
				c.temp_hp = thp
			log_line("%s shakes off the weariness (Tireless): %d temporary hit points." % [nm(c), thp])
		"camouflage":
			add_effect(c, {"name": "Camouflaged (+10 Stealth)", "tag": "camouflage", "src": c.id, "rounds": 99999, "tick_cid": c.id})
			log_line("%s spends a minute blending into the surroundings (Hide in Plain Sight): +10 to Stealth until moving." % nm(c))
		"beast_cmd_attack", "beast_cmd_other", "beast_call":
			_beast_command(c, a)
		"misty_wanderer", "tempestuous_magic":
			teleport(c, cellp)
			log_line("%s %s." % [nm(c), "steps through the mist" if a.id == "misty_wanderer" else "rides the storm winds"])
		"giants_might":
			add_effect(c, {"name": "Giant's Might", "tag": "giants_might", "src": c.id, "mods": {"save_adv": ["str"]}, "rounds": 10, "tick_cid": c.id})
			log_line("%s grows to giant size (Giant's Might)!" % nm(c))
		"dragon_wings", "otherworldly_wings":
			add_effect(c, {"name": "Wings", "tag": "wings", "src": c.id, "mods": {"fly": int(c.speed) if a.id == "dragon_wings" else 30}, "rounds": 99999, "tick_cid": c.id})
			log_line("%s spreads %s wings." % [nm(c), "draconic" if a.id == "dragon_wings" else "spectral"])
		"fold_wings":
			remove_effects_where(c, func(e): return e.get("tag", "") == "wings")
		"unearthly_recovery":
			heal_creature(c, eff_max_hp(c) / 2, c, "Unearthly Recovery")
		"warping_implosion":
			var left: Vector2i = c.pos
			teleport(c, cellp)
			log_line("%s vanishes with a warping implosion!" % nm(c))
			for o in all_combatants():
				if o.id == c.id or not alive(o) or o.hp <= 0 or cheb(o.pos, left) * 5 > 30:
					continue
				if not saving_throw(o, "str", best_spell_dc(c), c, {"magic": true}):
					apply_damage(o, [{"amount": Dice.roll("3d10").total, "type": "force"}], c, {"magic": true})
					if alive(o):
						pull_creature(o, Vector2(left) + Vector2(0.5, 0.5), cheb(o.pos, left) * 5)
		"shadow_walk":
			teleport(c, cellp)
			log_line("%s walks through the shadows." % nm(c))
		"tides_of_chaos":
			add_effect(c, {"name": "Tides of Chaos", "src": c.id, "one_roll": true, "mods": {"advantage_attack": true}, "rounds": 100, "tick_cid": c.id})
			c.tides_used = true
			log_line("%s bends the tides of chaos in their favour." % nm(c))
		"indestructible_life":
			heal_creature(c, Dice.d(8) + int(c.class_levels.get("warlock", 14)), c, "Indestructible Life")
		"elemental_gift":
			add_effect(c, {"name": "Elemental Gift", "tag": "elemental_flight", "src": c.id, "mods": {"fly": 30}, "rounds": 100, "tick_cid": c.id})
		"benign_transposition":
			var who := creature_at(cellp, c.id)
			if who.is_empty():
				teleport(c, cellp)
			else:
				var mine: Vector2i = c.pos
				c.pos = Vector2i(-99, -99)
				teleport(who, mine)
				c.pos = cellp
				log_line("%s and %s trade places." % [nm(c), nm(who)])
		"hypnotic_gaze":
			log_line("%s fixes %s with a Hypnotic Gaze." % [nm(c), nm(t)])
			if not saving_throw(t, "wis", best_spell_dc(c), c, {"cond": "charmed", "magic": true}):
				add_effect(t, {"name": "Hypnotic Gaze", "cond": "charmed", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end", "mods": {"speed_mult": 0.0}})
				add_effect(t, {"name": "Hypnotized", "cond": "incapacitated", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"countercharm":
			log_line("%s performs a Countercharm." % nm(c))
			for o in allies_of(c):
				if alive(o) and dist(o, c) <= 30:
					add_effect(o, {"name": "Countercharm", "tag": "countercharm", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		"mantle_of_inspiration":
			var thp := _mantle_thp(c)
			var picks: Array = allies_of(c, false).filter(func(o): return alive(o) and o.hp > 0 and dist(o, c) <= 60)
			picks.sort_custom(func(x, y): return x.hp * y.max_hp < y.hp * x.max_hp)
			log_line("%s weaves a Mantle of Inspiration." % nm(c))
			for i in mini(maxi(1, int(c.mods.cha)), picks.size()):
				grant_temp_hp(picks[i], thp, "Mantle of Inspiration")
		"unsettling_words":
			var die := "1d%d" % int(c.vals.get("bardic_die", 6))
			add_effect(t, {"name": "Unsettling Words", "src": c.id, "one_save": true, "mods": {"save_penalty_dice": die}, "rounds": 100, "tick_cid": c.id})
			log_line("%s's words unsettle %s (-%s on its next save)." % [nm(c), nm(t), die])
		"spirit_totem", "spirit_totem_unicorn":
			var kind := "bear" if a.id == "spirit_totem" else "unicorn"
			remove_effects_where(c, func(e): return e.get("tag", "") == "spirit_totem")
			add_effect(c, {"name": "Spirit Totem (%s)" % kind.capitalize(), "tag": "spirit_totem", "kind": kind, "at": cellp, "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s summons a %s spirit." % [nm(c), kind])
			if kind == "bear":
				for o in allies_of(c):
					if alive(o) and o.hp > 0 and cheb(o.pos, cellp) * 5 <= 30:
						grant_temp_hp(o, 5 + int(c.class_levels.get("druid", 2)), "Bear Spirit")
						add_effect(o, {"name": "Bear Spirit", "src": c.id, "mods": {"save_adv": ["str"]}, "rounds": 10, "tick_cid": c.id})
		# --- Fighter (2026-12 audit)
		"frost_rune":
			add_effect(c, {"name": "Frost Rune", "tag": "frost_rune", "src": c.id, "mods": {"save_flat": {"str": 2, "con": 2}}, "rounds": 100, "tick_cid": c.id})
			log_line("%s invokes the Frost Rune: +2 to Strength and Constitution checks and saves." % nm(c))
		"hill_rune":
			add_effect(c, {"name": "Hill Rune", "tag": "hill_rune", "src": c.id, "mods": {"resist": ["bludgeoning", "piercing", "slashing"]}, "rounds": 10, "tick_cid": c.id})
			log_line("%s invokes the Hill Rune: resistance to bludgeoning, piercing and slashing damage." % nm(c))
		"storm_rune":
			add_effect(c, {"name": "Storm Rune", "tag": "storm_rune", "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s invokes the Storm Rune and glimpses what is about to happen." % nm(c))
		"manifest_echo":
			_manifest_echo(c, cellp)
		"move_echo":
			var me2: Dictionary = echo_of(c, cellp)
			var from: Vector2i = me2.pos
			me2.pos = cellp
			events.append({"t": "move", "cid": me2.id, "path": [from, cellp]})
			log_line("%s's echo glides across the battlefield." % nm(c))
		"swap_echo":
			var se: Dictionary = _echo_at(c, cellp)
			var mine: Vector2i = c.pos
			se.pos = Vector2i(-1000, -1000)
			if not teleport(c, cellp):
				se.pos = cellp
				log_line("[color=#888]%s can't swap places there.[/color]" % nm(c))
				return true
			se.pos = mine
			events.append({"t": "teleport", "cid": se.id, "from": cellp, "to": mine})
			if s.in_combat:
				c.turn.moved = int(c.turn.get("moved", 0)) + 15
				sync_move(c)
			log_line("%s swaps places with their echo." % nm(c))
		"dismiss_echo":
			_vanish(_echo_at(c, cellp), "%s lets their echo fade." % nm(c))
		"unleash_incarnation":
			if not c.turn.has("once"):
				c.turn.once = {}
			c.turn.once.unleash = true
			log_line("%s unleashes a strike through the echo (Unleash Incarnation)!" % nm(c))
			_attack_from(c, echo_of(c, t.pos).pos, t, a.atk, {"ask_on_hit": true})
		"arcane_charge":
			if teleport(c, cellp):
				c.turn.arcane_charged = true
				log_line("%s vanishes and reappears in a crack of arcane force (Arcane Charge)." % nm(c))
		"psi_leap":
			if res_left(c, "psi_leap") > 0:
				spend_res(c, "psi_leap")
			else:
				spend_res(c, "psi_dice")
			add_effect(c, {"name": "Psi-Powered Leap", "tag": "psi_leap", "src": c.id, "mods": {"fly": 2 * int(c.speed)}, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s propels themself into the air with psionic force (fly %d ft this turn)." % [nm(c), 2 * int(c.speed)])
			sync_move(c)
		"bulwark_of_force":
			if res_left(c, "bulwark_of_force") > 0:
				spend_res(c, "bulwark_of_force")
			else:
				spend_res(c, "psi_dice")
			var who: Array = allies_of(c).filter(func(o): return alive(o) and o.hp > 0 and dist(o, c) <= 30 and not o.get("echo", false))
			who.sort_custom(func(x, y): return (0 if x.id == c.id else 1) * 1000 + float(x.hp) / maxi(1, x.max_hp) * 100 < (0 if y.id == c.id else 1) * 1000 + float(y.hp) / maxi(1, y.max_hp) * 100)
			var nb: int = maxi(1, int(c.mods.int))
			var names: PackedStringArray = []
			for o in who.slice(0, nb):
				remove_effects_where(o, func(e): return e.get("tag", "") == "bulwark_of_force")
				add_effect(o, {"name": "Bulwark of Force", "tag": "bulwark_of_force", "src": c.id, "rounds": 10, "tick_cid": c.id})
				names.append(nm(o))
			log_line("%s raises a Bulwark of Force: half cover for %s." % [nm(c), ", ".join(names)])
		"telekinetic_master_strike", "sudden_strike":
			_attack_with(c, t, a.atk, {"bonus_attack": true, "ask_on_hit": true})
		"psychic_teleport":
			var pr: int = Dice.d(int(c.vals.get("psi_die", 6)))
			if dist_to_cell(c, cellp) <= pr * 10:
				teleport(c, cellp)
				log_line("%s teleports in a flash of psychic light (Psychic Teleportation, %d ft)." % [nm(c), pr * 10])
			else:
				log_line("%s reaches for the space but the psychic jump falls short (%d ft): the die is spent." % [nm(c), pr * 10])
		"distant_step":
			teleport(c, cellp)
			c.turn.ds_steps = int(c.turn.get("ds_steps", 0)) + 1
			log_line("%s blinks across the planes (Distant Strike)." % nm(c))
		"versatile_trickster":
			add_effect(t, {"name": "Distracted (Mage Hand)", "tag": "distracted", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s's spectral hand distracts %s: advantage on attacks against it this turn (Versatile Trickster)." % [nm(c), nm(t)])
		"panache":
			log_line("%s goads %s with a dazzling display (Panache)." % [nm(c), nm(t)])
			var pc: Dictionary = ability_check(c, {"skill": "persuasion", "against": t, "label": "Persuasion (Panache)"})
			var ic: Dictionary = ability_check(t, {"skill": "insight", "label": "Insight", "vs": int(pc.total)})
			if int(pc.total) > int(ic.total):
				remove_effects_where(t, func(e): return e.get("tag", "") == "panache")
				add_effect(t, {"name": "Panache", "tag": "panache", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
				log_line("  %s can't take its eyes off %s: disadvantage on attacks against anyone else, no opportunity attacks on others." % [nm(t), nm(c)])
			else:
				log_line("  %s isn't taken in." % nm(t))
		"elegant_maneuver":
			c.turn.elegant = true
			log_line("%s readies an elegant maneuver: advantage on the next Acrobatics or Athletics check this turn." % nm(c))
		"ghost_walk":
			if res_left(c, "ghost_walk") > 0:
				spend_res(c, "ghost_walk")
			else:
				c.soul_trinkets = maxi(0, int(c.get("soul_trinkets", 0)) - 1)
				log_line("  A soul trinket crumbles to fuel the walk.")
			add_effect(c, {"name": "Ghost Walk", "tag": "ghost_walk", "src": c.id, "rounds": 100, "tick_cid": c.id, "tick_on": "start",
				"mods": {"fly": 10, "pass_creatures": true, "grants_disadvantage": true}})
			log_line("%s turns spectral (Ghost Walk): hovering, hard to hit, passing through creatures." % nm(c))
		"ethereal_step":
			add_effect(c, {"name": "Ethereal Step", "tag": "ethereal_step", "pocket": "ethereal:" + c.id, "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end",
				"mods": {"pass_creatures": true}})
			log_line("%s steps into the Ethereal Plane until the end of the turn (Ethereal Step)." % nm(c))
		# --- Wizard (2026-12 audit)
		"the_third_eye":
			var eye := str(opts.get("eye", "darkvision"))
			var eff := {"name": "The Third Eye", "tag": "third_eye", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {}}
			match eye:
				"invisible":
					eff.name = "The Third Eye (see invisible, 10 ft)"
					eff.mods = {"see_invisible_ft": 10}
				"ethereal":
					eff.name = "The Third Eye (ethereal sight, 60 ft)"
				"comprehension":
					eff.name = "The Third Eye (reads any language)"
				_:
					eff.name = "The Third Eye (darkvision 60 ft)"
					eff.senses = "darkvision 60 ft"
			add_effect(c, eff)
			log_line("%s opens %s: until the next rest." % [nm(c), str(eff.name)])
		"command_undead":
			log_line("%s speaks a word of command to %s (Command Undead)." % [nm(c), nm(t)])
			var cu_int: int = int(t.get("scores", {}).get("int", 10))
			if saving_throw(t, "cha", int(caster_entry(c, "wizard").get("dc", best_spell_dc(c))), c, {"magic": true, "adv": 1 if cu_int >= 8 else 0}):
				log_line("  %s resists the command." % nm(t))
			else:
				# One undead at a time: the last one goes its own way again.
				for o in all_combatants():
					remove_effects_where(o, func(e): return e.get("cmd_undead", false) and str(e.get("src", "")) == c.id)
				var ce := {"name": "Commanded by %s" % c.name, "tag": "dominated", "cmd_undead": true, "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {}}
				if cu_int >= 12:
					ce.save_at = int(s.get("clock", 0)) + 600
				add_effect(t, ce)
				refresh_teams()
				log_line("  %s bows its head: it obeys %s until the wizard commands another.%s" % [nm(t), nm(c), " It is clever enough to try again every hour." if cu_int >= 12 else ""])
		"minor_conjuration":
			if c.get("inventory", null) is Array:
				for old in Inventory.list(c).duplicate():
					if str(old.get("conj", "")) != "":
						Inventory.list(c).erase(old)
			var ci: Dictionary = Inventory.add(c, str(opts.get("item", "")), 1, {"conj": c.id, "until": int(s.get("clock", 0)) + 600})
			if ci.is_empty():
				log_line("[color=#888]Nothing takes shape.[/color]")
			else:
				log_line("%s conjures %s out of thin air (Minor Conjuration): it glows faintly and lasts 1 hour." % [nm(c), Inventory.display_name(ci)])
		"shapechanger":
			c.form = CombatantFactory.wild_shape_form(str(opts.get("form", "")))
			start_concentration(c, "polymorph", "Polymorph")
			add_effect(c, {"name": "Polymorphed (%s)" % str(c.form.name), "tag": "wild_shape", "form_effect": true, "src": c.id, "spell": "polymorph", "conc": true, "rounds": 600, "tick_cid": c.id})
			log_line("%s casts [b][color=#c8a0ff]Polymorph[/color][/b] without a slot and becomes a [b]%s[/b] (Shapechanger)." % [nm(c), str(c.form.name)])
			fx("burst", c.pos, c.pos, "#7fdc7f")
		"mt_panacea":
			log_line("%s crushes the transmuter's stone over %s (Master Transmuter: Panacea)." % [nm(c), nm(t)])
			remove_effects_where(t, func(e): return str(e.get("spell", "")) in CURSE_SPELLS or str(e.get("tag", "")) in CURSE_TAGS or e.get("curse", false) or e.get("disease", false) or e.get("cond", "") == "poisoned")
			Inventory.break_curses(t)
			heal_creature(t, eff_max_hp(t), c, "Panacea")
			sync_move(t)
			log_line("  Every curse, disease and poison on %s is gone, and its wounds close." % nm(t))
		"mt_restore_life":
			t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			t.hp = 1
			remove_effects_where(t, func(e): return e.get("cond", "") == "poisoned" or e.get("disease", false))
			log_line("%s crushes the transmuter's stone over %s (Master Transmuter: Restore Life): %s returns to life with 1 hit point." % [nm(c), nm(t), nm(t)])
		"mt_other":
			if str(opts.get("mt", "transform")) == "youth":
				log_line("%s crushes the transmuter's stone (Master Transmuter: Restore Youth): a creature it touches looks %d years younger (never younger than 13). Its life isn't extended." % [nm(c), Dice.roll("3d10").total])
			else:
				log_line("%s crushes the transmuter's stone (Master Transmuter: Major Transformation): after 10 minutes of work, one nonmagical object of up to a 5-ft cube becomes another of similar size and equal or lesser value. The DM says what it is." % nm(c))
		"manifest_mind":
			if res_left(c, "manifest_mind") > 0:
				spend_res(c, "manifest_mind")
			else:
				var ml: int = lowest_slot(c, 1)
				spend_slot(c, ml)
				log_line("  (%s spends a level %d slot to call it again.)" % [nm(c), ml])
			remove_effects_where(c, func(e): return e.get("tag", "") == "manifest_mind")
			add_effect(c, {"name": "Manifest Mind", "tag": "manifest_mind", "pos": cellp, "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {}})
			fx("burst", cellp, cellp, "#9fd8ff", [], "buff")
			log_line("%s's spellbook wakes: its mind manifests as a spectral shape nearby (Manifest Mind). Spells can be cast from its space %d more time%s today." % [nm(c), res_left(c, "mind_cast"), "" if res_left(c, "mind_cast") == 1 else "s"])
		"move_mind":
			manifest_mind_of(c).pos = cellp
			log_line("%s's Manifest Mind drifts across the battlefield." % nm(c))
		"dismiss_mind":
			remove_effects_where(c, func(e): return e.get("tag", "") == "manifest_mind")
			log_line("%s's Manifest Mind fades." % nm(c))
		"event_horizon":
			if res_left(c, "event_horizon") > 0:
				spend_res(c, "event_horizon")
			else:
				var el: int = lowest_slot(c, 3)
				spend_slot(c, el)
				log_line("  (%s spends a level %d slot.)" % [nm(c), el])
			start_concentration(c, "event_horizon", "Event Horizon")
			add_effect(c, {"name": "Event Horizon", "tag": "event_horizon", "src": c.id, "spell": "event_horizon", "conc": true, "rounds": 10, "tick_cid": c.id})
			fx("burst", c.pos, c.pos, "#6a5acd", [], "buff")
			log_line("%s becomes the centre of a crushing gravity (Event Horizon): enemies starting their turn within 30 ft are held or slowed." % nm(c))
		_:
			if a.id.begins_with("bead_give:"):
				var gb: Dictionary = {}
				for be in c.effects:
					if str(be.get("eid", "")) == str(a.get("eid", "")):
						gb = be
				if gb.is_empty():
					return true
				c.effects.erase(gb)
				gb.tick_cid = t.id
				t.effects.append(gb)
				if s.in_combat:
					c.turn.interacted = true
				log_line("%s hands the grey bead to %s (Arcane Abeyance)." % [nm(c), nm(t)])
				return true
			return false
	return true

# ---------------------------------------------------------------- bard colleges and barbarian paths (2026-12 audit)

## Universal Speech, Performance of Creation, Animating Performance: the free use if it's left, else the lowest spell
## slot of the level the feature asks for.
func _pay_res_or_slot(c: Dictionary, a: Dictionary) -> void:
	var r := str(a.get("alt_res", ""))
	if r != "" and res_left(c, r) > 0:
		spend_res(c, r)
		return
	# Trance of Order, Clockwork Cavalcade: sorcery points instead of a spell slot.
	if int(a.get("sp_alt", 0)) > 0:
		spend_res(c, "sorcery_points", int(a.sp_alt))
		log_line("  (%s spends %d sorcery points.)" % [nm(c), int(a.sp_alt)])
		return
	var lv := lowest_slot(c, int(a.get("slot_alt", 1)))
	if lv > 0 and spend_slot(c, lv):
		log_line("  (%s spends a level %d spell slot.)" % [nm(c), lv])

## The highest expended spell slot of `t` of level `up_to` or lower (pact slots too), or 0.
func spent_slot_up_to(t: Dictionary, up_to: int) -> int:
	for L in range(mini(up_to, t.get("slots_max", []).size()), 0, -1):
		if int(t.slots_used[L - 1]) > 0:
			return L
	if int(t.get("pact_used", 0)) > 0 and int(t.get("pact_level", 0)) <= up_to:
		return int(t.pact_level)
	return 0

## Does `o` have an effect of a spell of 1st level or higher on it (Magic Awareness)?
func under_spell(o: Dictionary) -> bool:
	return o.get("effects", []).any(func(e): return str(e.get("spell", "")) != "" and int(Data.spell(str(e.spell)).get("level", 0)) >= 1)

## What Performance of Creation can make: a nonmagical weapon, armor, piece of gear, tool, light, focus or clothing
## worth up to 20 gp per bard level (any value with Creative Crescendo, any_price). Not valuables, components,
## consumables or food: [[item id, label], ...].
func creation_items(c: Dictionary, any_price := false) -> Array:
	var cap: int = 2000 * int(c.get("class_levels", {}).get("bard", 3))
	var out: Array = []
	for d in Data.items.values():
		var k := str(d.get("kind", ""))
		if not (k in ["weapon", "armor"] or (k == "gear" and str(d.get("cat", "")) in ["adventuring", "light", "tool", "clothing", "focus", "pack"])):
			continue
		if Inventory.is_magic(d) or Inventory.bundle_of(d) > 1 or (not any_price and int(d.get("price", 0)) > cap):
			continue
		out.append([str(d.id), "%s (%s gp)" % [str(d.name), str(snappedf(int(d.get("price", 0)) / 100.0, 0.01))]])
	out.sort_custom(func(x, y): return x[1] < y[1])
	return out

## Bard college and barbarian path actions from the 2026-12 audit. Returns true when `a` was one of them.
func _bard_barb_feature(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> bool:
	match a.id:
		"magic_awareness":
			log_line("%s opens their senses to the magic around them (Magic Awareness)." % nm(c))
			add_effect(c, {"name": "Magic Awareness", "tag": "magic_awareness", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			var seen := 0
			for o in all_combatants():
				if not alive(o) or not o.has("pos") or dist(o, c) > 60:
					continue
				var schools: Array = []
				for e in o.get("effects", []):
					var sid := str(e.get("spell", ""))
					if sid != "" and int(Data.spell(sid).get("level", 0)) >= 1:
						var sch := str(Data.spell(sid).get("school", "unknown"))
						if not sch in schools:
							schools.append(sch)
				if schools.is_empty():
					continue
				seen += 1
				var hid: bool = o.get("hidden", false) or has_cond(o, "invisible")
				log_line("  %s: %s magic%s." % [str(o.name), ", ".join(schools), " (unseen, but you know where it is)" if hid else ""])
				if hid:
					float_text(o.id, "Magic sensed", "#c8a0ff")
			if seen == 0:
				log_line("  No spell lingers on any creature within 60 ft.")
			return true
		"bolstering_magic":
			if str(opts.get("mode", "bolster")) == "slot":
				var d3: int = Dice.d(3)
				var lv: int = spent_slot_up_to(t, d3)
				t.bolster_slot = true
				if lv <= 0:
					log_line("%s touches %s (Bolstering Magic, %d): no expended slot that low, and the magic fizzles." % [nm(c), nm(t), d3])
					return true
				if lv - 1 < t.get("slots_max", []).size() and int(t.slots_used[lv - 1]) > 0:
					t.slots_used[lv - 1] = int(t.slots_used[lv - 1]) - 1
				else:
					t.pact_used = maxi(0, int(t.pact_used) - 1)
				log_line("%s touches %s (Bolstering Magic, %d): a level %d spell slot comes back." % [nm(c), nm(t), d3, lv])
			else:
				remove_effects_where(t, func(e): return e.get("tag", "") == "bolstered")
				add_effect(t, {"name": "Bolstered (+1d3)", "tag": "bolstered", "src": c.id, "mods": {"attack_dice": "1d3", "check_dice": "1d3"}, "rounds": 100, "tick_cid": c.id})
				log_line("%s touches %s: raw magic bolsters it, +1d3 to attacks and checks for 10 minutes (Bolstering Magic)." % [nm(c), nm(t)])
			fx("burst", t.pos, t.pos, "#c8a0ff", [], "buff")
			return true
		"unbreakable_majesty":
			add_effect(c, {"name": "Unbreakable Majesty", "tag": "unbreakable_majesty", "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s takes on an unbreakable, magical majesty." % nm(c))
			fx("burst", c.pos, c.pos, "#f0c0ff", [], "buff")
			return true
		"enthralling_performance":
			var edc: int = best_spell_dc(c)
			var en: int = maxi(1, int(c.mods.get("cha", 0)))
			log_line("%s performs for a minute, weaving fascination into every note (Enthralling Performance)." % nm(c))
			var cands: Array = all_combatants().filter(func(o): return alive(o) and int(o.hp) > 0 and o.id != c.id and o.team != c.team \
				and str(o.get("type", "")) == "humanoid" and o.has("pos") and dist(o, c) <= 60 and can_see(o, c))
			cands.sort_custom(func(x, y): return dist(x, c) < dist(y, c))
			if cands.is_empty():
				log_line("  No humanoid watched.")
			for o in cands.slice(0, en):
				if saving_throw(o, "wis", edc, c, {"magic": true, "cond": "charmed"}):
					log_line("  %s is unmoved." % nm(o))
				else:
					add_effect(o, {"name": "Enthralled by %s" % c.name, "cond": "charmed", "tag": "pacified", "src": c.id, "rounds": 600, "tick_cid": c.id, "end_on_damage": true})
					log_line("  %s now counts %s as a friendly acquaintance." % [nm(o), nm(c)])
			return true
		"words_of_terror":
			log_line("%s speaks quietly with %s for a minute (Words of Terror)." % [nm(c), nm(t)])
			if saving_throw(t, "wis", best_spell_dc(c), c, {"magic": true, "cond": "frightened"}):
				log_line("  %s shrugs the words off, never knowing what was tried." % nm(t))
			else:
				add_effect(t, {"name": "Words of Terror", "cond": "frightened", "src": c.id, "rounds": 600, "tick_cid": c.id})
				log_line("  Dread settles over %s: it is frightened of %s for an hour." % [nm(t), nm(c)])
			return true
		"wear_shadow":
			var who := str(c.get("shadow", {}).get("name", "someone"))
			c.erase("shadow")
			add_effect(c, {"name": "Wearing %s's shadow" % who, "tag": "mantle_shadow", "disguise": who, "src": c.id, "rounds": 600, "tick_cid": c.id})
			log_line("%s puts on the shadow of %s and takes on its appearance (Mantle of Whispers)." % [nm(c), who])
			return true
		"shadow_lore":
			log_line("%s whispers a secret only %s should know (Shadow Lore)." % [nm(c), nm(t)])
			if saving_throw(t, "wis", best_spell_dc(c), c, {"magic": true, "cond": "charmed"}):
				log_line("  %s holds its nerve." % nm(t))
			else:
				add_effect(t, {"name": "Shadow Lore", "cond": "charmed", "tag": "pacified", "src": c.id, "rounds": 4800, "tick_cid": c.id})
				log_line("  %s is charmed by %s for 8 hours, terrified its secret will get out: it won't harm %s's side." % [nm(t), nm(c), nm(c)])
			return true
		"universal_speech":
			_pay_res_or_slot(c, a)
			var un: int = maxi(1, int(c.mods.get("cha", 0)))
			var heard: Array = all_combatants().filter(func(o): return alive(o) and o.id != c.id and o.has("pos") and dist(o, c) <= 60).slice(0, un)
			for o in heard:
				add_effect(o, {"name": "Understands %s" % c.name, "tag": "universal_speech", "src": c.id, "rounds": 600, "tick_cid": c.id})
			log_line("%s speaks, and %s understand every word for the next hour (Universal Speech)." % [nm(c), ", ".join(heard.map(func(o): return str(o.name))) if not heard.is_empty() else "no one nearby"])
			return true
		"performance_of_creation", "creative_crescendo":
			if a.id == "performance_of_creation":
				_pay_res_or_slot(c, a)
				for o in all_combatants():
					if o.get("inventory", null) is Array:
						for old in o.inventory.duplicate():
							if str(old.get("conj", "")) == str(c.id) and old.get("creation", false):
								o.inventory.erase(old)
				c.crescendo_left = maxi(1, int(c.mods.get("cha", 0))) - 1 if c.features.has("creative_crescendo") else 0
			else:
				c.crescendo_left = int(c.get("crescendo_left", 0)) - 1
			var ci: Dictionary = Inventory.add(c, str(opts.get("item", "")), 1, {"conj": c.id, "creation": true, "until": int(s.get("clock", 0)) + 600 * int(c.prof)})
			if ci.is_empty():
				log_line("[color=#888]Nothing takes shape.[/color]")
			else:
				log_line("%s's performance spins %s out of thin air: it shimmers faintly and lasts %d hours (Performance of Creation)." % [nm(c), Inventory.display_name(ci), int(c.prof)])
			return true
		"animating_performance":
			_pay_res_or_slot(c, a)
			for old in companions_of(c):
				if old.get("dancing", false):
					_vanish(old, "")
			purge_gone()
			var o2: Dictionary = CombatantFactory.dancing_item(new_id("s"), c, int(caster_entry(c, "bard").get("attack", int(c.prof) + int(c.mods.get("cha", 0)))))
			var spot := _free_spot_near(cellp, int(o2.sz))
			if spot.x < 0:
				log_line("  There's no room for it to move.")
				return true
			o2.pos = spot
			var g := new_id("g")
			o2.summon_group = g
			s.combatants[o2.id] = o2
			_join_after_caster(c, [o2])
			add_effect(c, {"name": "Animating Performance (Dancing Item)", "tag": "summon_timer", "src": c.id, "summon_group": g, "rounds": 600, "tick_cid": c.id, "tick_on": "start"})
			fx("burst", spot, spot, "#c8a0ff", [], "buff")
			log_line("%s's performance sets an object dancing: a Dancing Item (AC %d, %d HP) joins the fight for an hour." % [nm(c), int(o2.ac), int(o2.max_hp)])
			return true
	return false

# ---------------------------------------------------------------- wizard traditions (2026-12 audit)

## Arcane Abeyance (Chronurgy 10th): the action that releases the spell frozen in bead effect `e`, for whoever
## holds it. The spell uses the chronurgist's save DC and attack bonus, at the level it was cast; the holder is its
## caster for everything else (concentration, lines of sight). Releasing takes an action whatever the spell.
func _bead_action(c: Dictionary, e: Dictionary) -> Dictionary:
	var sid := str(e.get("bead_spell", ""))
	var sp: Dictionary = Data.spell(sid)
	if sp.is_empty():
		return {}
	var lvl: int = int(e.get("bead_slot", int(sp.get("level", 1))))
	var entry := {"class": "bead", "name": "Arcane Abeyance", "ability": "int", "mod": 0, "dc": int(e.get("dc", 13)), "attack": int(e.get("attack", 5)),
		"spells": [sid], "bonus_spells": [], "pact": false, "max_level": lvl}
	var a: Dictionary = _spell_action(c, entry, sid)
	a.id = "bead:" + str(e.eid)
	a.name = "Release Bead: %s" % str(sp.name)
	a.bead = str(e.eid)
	a.slots = [lvl]
	a.innate = false
	a.free_at = 0
	a.split = false
	a.cost = "action"
	a.base_cost = "action"
	a.quickened = false
	a.cat = "feature"
	a.desc = "Arcane Abeyance: crush the bead and let go the spell frozen in it (level %d, save DC %d, spell attack %+d). %s" % [lvl, int(entry.dc), int(entry.attack), str(sp.get("summary", ""))]
	a.enabled = true
	a.reason = ""
	if not sp.get("combat", null) is Dictionary:
		a.desc += " [Not automated in combat]"
	return a

## What Minor Conjuration can make: ordinary gear of 10 lb or less (tools, adventuring gear, lights, clothes). Not
## weapons or armour (the object vanishes when it deals or takes damage), nothing magical, and nothing whose worth
## is the point of it (gems, spell components, food, potions): [[item id, name], ...].
func minor_conjuration_items() -> Array:
	var out: Array = []
	for d in Data.items.values():
		if str(d.get("kind", "")) != "gear" or not str(d.get("cat", "")) in ["adventuring", "light", "tool", "clothing"]:
			continue
		if float(d.get("lb", 0)) > 10.0 or Inventory.is_magic(d) or Inventory.bundle_of(d) > 1:
			continue
		out.append([str(d.id), str(d.name)])
	out.sort_custom(func(x, y): return x[1] < y[1])
	return out

## Conjured objects whose hour is up vanish from whoever carries them.
func _tick_conjured() -> void:
	var now: int = int(s.get("clock", 0))
	for c in all_combatants():
		if not c.get("inventory", null) is Array:
			continue
		for e in c.inventory.duplicate():
			if str(e.get("conj", "")) != "" and int(e.get("until", 0)) <= now:
				c.inventory.erase(e)
				log_line("%s winks out of existence in %s's hands (%s)." % [Inventory.display_name(e), nm(c), "Performance of Creation" if e.get("creation", false) else "Minor Conjuration"])

## Durable Summons (Conjuration 14th): creatures summoned or created with a conjuration spell start with 30
## temporary hit points.
func _durable_summons(c: Dictionary, sp: Dictionary, made: Array) -> void:
	_mighty_summoner(c, made)
	if not c.get("features", {}).has("durable_summons") or str(sp.get("school", "")) != "conjuration" or made.is_empty():
		return
	for o in made:
		o.temp_hp = maxi(int(o.get("temp_hp", 0)), 30)
	log_line("  Durable Summons: %s with 30 temporary hit points." % ("it arrives" if made.size() == 1 else "they arrive"))

## Event Horizon (Graviturgy 14th): `c` starts its turn within 30 ft of a hostile graviturgist holding the field.
func _event_horizon(c: Dictionary) -> void:
	for p in all_combatants():
		if p.id == c.id or not has_tag(p, "event_horizon") or not alive(p) or int(p.hp) <= 0 or not hostile(p, c) or not same_space(p, c) or dist(p, c) > 30:
			continue
		if not alive(c) or int(c.hp) <= 0:
			return
		log_line("%s strains against %s's Event Horizon." % [nm(c), nm(p)])
		var saved: bool = saving_throw(c, "str", int(caster_entry(p, "wizard").get("dc", best_spell_dc(p))), p, {"magic": true})
		var dmg: int = Dice.roll("2d10").total
		apply_damage(c, [{"amount": dmg / 2 if saved else dmg, "type": "force"}], p, {"magic": true})
		if not alive(c):
			return
		remove_effects_where(c, func(e): return e.get("tag", "") == "event_horizon_hold" and str(e.get("src", "")) == p.id)
		if saved:
			add_effect(c, {"name": "Event Horizon (3 ft of movement per foot)", "tag": "event_horizon_hold", "src": p.id, "mods": {"speed_mult": 0.34}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
		else:
			add_effect(c, {"name": "Event Horizon (speed 0)", "tag": "event_horizon_hold", "src": p.id, "mods": {"speed_mult": 0.0}, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
			log_line("  %s can't move this turn." % nm(c))

# ---------------------------------------------------------------- raising the dead (Animate Dead, Create Undead)
# combat.raise: {tiers: [[slot, {monster id: how many}], ...] (the highest tier the slot reaches), per_slot: more of
# each per slot level above the spell's own, reassert / reassert_per_slot: how many undead a casting keeps control
# of instead}. The undead rise from the bodies of slain Small or Medium humanoids within range, act right after
# the caster and obey for 24 hours (o.thrall = spell id, o.thrall_until = the clock round control ends); after
# that they turn on the living. Casting the spell again with no body in reach renews the control.

## {monster id: how many} for a casting at `slot` (base level `base`).
func raise_undead_table(rz: Dictionary, slot: int, base: int) -> Dictionary:
	var out: Dictionary = {}
	for tier in rz.get("tiers", []):
		if slot >= int(tier[0]):
			out = (tier[1] as Dictionary).duplicate()
	for k in out.keys():
		if Data.monster(str(k)).is_empty():
			out.erase(k)
		else:
			out[k] = int(out[k]) + int(rz.get("per_slot", 0)) * maxi(0, slot - base)
	return out

## Slain Small or Medium humanoids within `ft` of `c` that haven't been raised yet, nearest first.
func raisable_bodies(c: Dictionary, ft: int) -> Array:
	var out: Array = all_combatants().filter(func(m): return m.get("kind", "") == "monster" and (m.get("dead", false) or m.get("death", {}).get("dead", false)) \
		and not m.get("gone", false) and not m.get("raised", false) and m.has("pos") and str(m.get("type", "")) == "humanoid" \
		and str(m.get("size", "medium")) in ["small", "medium"] and dist_to_cell(c, m.pos) <= ft)
	out.sort_custom(func(x, y): return dist_to_cell(c, x.pos) < dist_to_cell(c, y.pos))
	return out

## The undead `c` controls through spell `sid` ("" for any).
func thralls_of(c: Dictionary, sid := "") -> Array:
	return all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(c.get("id", "?")) and not o.dead and str(o.get("thrall", "")) != "" and (sid == "" or str(o.thrall) == sid))

func _sp_raise_undead(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var rz: Dictionary = cbd.get("raise", {})
	var slot: int = int(ctx.slot)
	var table: Dictionary = raise_undead_table(rz, slot, int(sp.level))
	var form := str(ctx.opts.get("form", ""))
	if not table.has(form):
		form = str(table.keys()[0]) if not table.is_empty() else ""
	if form == "":
		log_line("  Nothing stirs.")
		return true
	var want: int = int(table[form])
	# Undead Thralls (Necromancy 6th): Animate Dead raises one more.
	if c.features.has("undead_thralls") and sp.id == "animate_dead":
		want += 1
	var until: int = int(s.get("clock", 0)) + 14400
	var made: Array = []
	for body in raisable_bodies(c, maxi(10, int(sp.get("range", 10)))):
		if made.size() >= want:
			break
		var o: Dictionary = summon_creature(c, form, body.pos, {"dismissable": false})
		if o.is_empty():
			continue
		body.raised = true
		o.thrall = str(sp.id)
		o.thrall_until = until
		o.summary = "%s, raised by %s" % [str(o.summary).get_slice(",", 0), c.name]
		_thrall_boost(c, o)
		made.append(o)
	if made.is_empty():
		# No body in reach: the casting keeps control of undead raised before.
		var kept: Array = thralls_of(c, str(sp.id))
		kept.sort_custom(func(x, y): return int(x.get("thrall_until", 0)) < int(y.get("thrall_until", 0)))
		var n: int = int(rz.get("reassert", 4)) + int(rz.get("reassert_per_slot", 0)) * maxi(0, slot - int(sp.level))
		kept = kept.slice(0, n)
		if kept.is_empty():
			log_line("  There is no body to raise within reach, and no undead to command.")
			return true
		for o in kept:
			o.thrall_until = until
		log_line("  %s renews the hold over %s for another 24 hours." % [nm(c), ", ".join(kept.map(func(o): return nm(o)))])
		return true
	enter_initiative(c, made)
	fx("burst", made[0].pos, made[0].pos, "#8a9a5b", [], "buff")
	log_line("  %s rise%s and obey%s %s for 24 hours. Cast the spell again before then to keep control." % [", ".join(made.map(func(o): return nm(o))), "s" if made.size() == 1 else "", "s" if made.size() == 1 else "", nm(c)])
	if made.size() < want:
		log_line("  [color=#999](There were bodies for only %d of the %d it could raise.)[/color]" % [made.size(), want])
	return true

## Undead Thralls (Necromancy 6th): an undead the necromancer creates with a necromancy spell has its hit point
## maximum raised by the wizard level and adds the wizard's proficiency bonus to its weapon damage rolls.
func _thrall_boost(c: Dictionary, o: Dictionary) -> void:
	if not c.get("features", {}).has("undead_thralls"):
		return
	var wl: int = int(c.get("class_levels", {}).get("wizard", 6))
	o.max_hp = int(o.max_hp) + wl
	o.hp = o.max_hp
	var atks: Array = []
	for atk in o.get("attacks", []):
		var d2: Dictionary = (atk as Dictionary).duplicate(true)
		if not d2.get("spell_attack", false) and not (d2.get("damage", []) as Array).is_empty():
			d2.damage[0].dice = Dice.add(str(d2.damage[0].dice), str(int(c.prof)))
		atks.append(d2)
	o.attacks = atks
	o.thrall_boost = true

## The hold over raised undead runs out after 24 hours: they turn on the living. An undead of Intelligence 12 or
## more under Command Undead repeats its save every hour.
func _check_thralls() -> void:
	var now: int = int(s.get("clock", 0))
	var changed := false
	for o in all_combatants():
		if str(o.get("thrall", "")) != "" and not o.dead and int(o.get("thrall_until", 0)) <= now:
			var boss: Dictionary = C(str(o.get("summoner", "")))
			o.erase("thrall")
			o.erase("thrall_until")
			o.kind = "monster"
			o.team = "enemy" if str(boss.get("team", "party")) != "enemy" else "party"
			o.owner = 1
			o.ai = true
			o.summoner = ""
			o.vanishes = false
			_order_remove(str(o.id))
			if s.in_combat:
				join_initiative(o)
			log_line("[color=#ff9c8f]The magic binding %s has run out: it is no one's servant now, and it hates the living.[/color]" % str(o.name))
		for e in o.get("effects", []).duplicate():
			if not e.get("cmd_undead", false) or not e.has("save_at") or int(e.save_at) > now or not alive(o):
				continue
			var boss2: Dictionary = C(str(e.get("src", "")))
			if boss2.is_empty():
				continue
			log_line("%s strains against %s's command." % [nm(o), nm(boss2)])
			if saving_throw(o, "cha", int(caster_entry(boss2, "wizard").get("dc", best_spell_dc(boss2))), boss2, {"magic": true, "adv": 1}):
				o.effects.erase(e)
				changed = true
				log_line("  %s breaks free of the command." % nm(o))
			else:
				e.save_at = now + 600
	if changed:
		refresh_teams()

# ================================================================ rests & DM tools

# ---------------------------------------------------------------- rests and restcasting
# A rest runs in two steps so casters can "restcast" (PHB p.186, 2014 rules): begin_*_rest lets the hours
# pass (shorter spells and effects run out), then, while s.resting is open, the party may cast spells; the rest
# ends with finish_rest, which recovers slots, hit points and features. A spell cast in that last stretch
# lasts from then on, and the slot it used comes back: Aid's extra hit points are healed too, an 8-hour Mage
# Armor is up on waking. A long rest is interrupted by "a period of strenuous activity — at least 1 hour of
# walking, fighting, casting spells, or similar adventuring activity" (PHB p.186), so each resting character
# may spend up to 59 minutes 59 seconds in all on casting (rituals count their extra 10 minutes), other
# downtime tasks (rest_task) and fighting; the same cap is used for a short rest. A fight breaks a short
# rest; a long rest survives less than an hour of it (see start_combat / end_combat).
# short_rest() / long_rest() do both steps at once.

const REST_CAST_CAP := 3600   # seconds of strenuous activity that interrupt the rest (3599 = 59:59 is allowed)
const RITUAL_EXTRA := 600     # a ritual takes 10 minutes longer than the spell's casting time
## Casting times the data only gives as "minute" or "hour", in seconds, where it isn't 1 minute / 1 hour.
const CAST_SECONDS := {"find_steed": 600, "find_greater_steed": 600, "fabricate": 600, "prayer_of_healing": 600,
	"heroes_feast": 600, "mordenkainens_private_sanctum": 600, "forbiddance": 600, "guards_and_wards": 600,
	"contingency": 600, "planar_ally": 600, "awaken": 28800, "hallow": 86400, "simulacrum": 43200}

## The rest in progress ({} when none): {"kind": "short" | "long", "who": ids that will benefit,
## "spent": {cid: seconds of strenuous activity so far}, "tasks": [{cid, what, s}], "cast_s": the most
## any one character has spent (for display)}.
func resting() -> Dictionary:
	var r = s.get("resting", {})
	return r if r is Dictionary else {}

## Seconds of strenuous activity creature `cid` has spent during the rest in progress.
func rest_spent(cid: String) -> int:
	var sp = resting().get("spent", {})
	return int(sp.get(cid, 0)) if sp is Dictionary else 0

## Seconds creature `cid` can still spend without spoiling its rest (3599 = 59:59 at the start; 0 when no
## rest is on or the creature isn't resting).
func rest_time_left(cid: String) -> int:
	var r := resting()
	if r.is_empty() or not cid in r.get("who", []):
		return 0
	return maxi(0, REST_CAST_CAP - 1 - rest_spent(cid))

## Book `secs` of activity for `c` during the rest in progress (nothing if no rest, or `c` isn't resting).
## `kind`: "task", "spell" (a casting; rest_attach adds what it left running) or "fight" (its rounds already
## ran the clocks down, so it stays out of the casting order).
func _rest_spend(c: Dictionary, secs: int, what: String, kind := "task") -> void:
	var r := resting()
	if r.is_empty() or not c.id in r.get("who", []) or secs <= 0:
		return
	if not r.get("spent", null) is Dictionary:
		r.spent = {}
	if not r.get("tasks", null) is Array:
		r.tasks = []
	r.spent[c.id] = int(r.spent.get(c.id, 0)) + secs
	r.seq = int(r.get("seq", 0)) + 1
	r.tasks.append({"cid": c.id, "what": what, "s": secs, "id": "t%d" % int(r.seq), "kind": kind})
	r.cast_s = maxi(int(r.get("cast_s", 0)), int(r.spent[c.id]))

# The order of the last hour. Whatever a character does in the pause happens, in the rules' time, inside the
# rest's last hour, which ends when the rest does. Each character puts their casting and tasks in an order (by
# default every task first, then the spells from the longest-lasting to the shortest, so each spell runs from
# as near the end as it can); when the rest ends, a spell has already run for the time of everything after it
# in that order. The last one lasts its full duration from the end of the rest. Fights during the pause really
# happened, their rounds already counted, so they aren't part of the order.

## Everything that is running down now: {"eff": {eid: holder id}, "zones": {zid: true}, "items": {uid: holder id}}.
func _timed_snapshot() -> Dictionary:
	var eff := {}
	var items := {}
	for o in all_combatants():
		for e in o.get("effects", []):
			eff[str(e.get("eid", ""))] = str(o.id)
		for it in Inventory.list(o):
			if it.has("until"):
				items[str(it.get("uid", ""))] = str(o.id)
	var zones := {}
	for z in s.get("zones", []):
		zones[str(z.get("zid", ""))] = true
	return {"eff": eff, "zones": zones, "items": items}

## After `c` acted in the pause: if that booked a casting (a task added since `n0`), keep on it what started
## running since `before` (a snapshot).
func _rest_attach(c: Dictionary, before: Dictionary, n0: int) -> void:
	var tasks: Array = resting().get("tasks", [])
	if tasks.size() <= n0:
		return
	var t: Dictionary = tasks[tasks.size() - 1]
	if str(t.get("cid", "")) != str(c.id):
		return
	var now := _timed_snapshot()
	var timed := {"eff": [], "zones": [], "items": []}
	for eid in now.eff:
		if not before.eff.has(eid):
			timed.eff.append([now.eff[eid], eid])
	for zid in now.zones:
		if not before.zones.has(zid):
			timed.zones.append(zid)
	for uid in now.items:
		if not before.items.has(uid):
			timed.items.append([now.items[uid], uid])
	t.kind = "spell"
	t.timed = timed
	var longest := 0
	for pair in timed.eff:
		var e := _effect_by_eid(C(str(pair[0])), str(pair[1]))
		longest = maxi(longest, int(e.get("rounds", 0)))
	for zid in timed.zones:
		for z in s.get("zones", []):
			if str(z.get("zid", "")) == str(zid):
				longest = maxi(longest, int(z.get("rounds", 0)))
	t.dur = longest   # 0: nothing that runs down (an instant spell, or one lasting until dispelled)
	t.spell = str(c.get("last_spell", ""))

func _effect_by_eid(o: Dictionary, eid: String) -> Dictionary:
	for e in o.get("effects", []):
		if str(e.get("eid", "")) == eid:
			return e
	return {}

## The order of `cid`'s last hour in the rest in progress: task ids, the first done first and the last ending
## with the rest. Fights aren't in it.
func rest_order(cid: String) -> Array:
	var r := resting()
	var mine: Array = r.get("tasks", []).filter(func(t): return str(t.get("cid", "")) == cid and str(t.get("kind", "task")) != "fight" and t.has("id"))
	var ids: Array = mine.map(func(t): return str(t.id))
	var custom = r.get("order", {}).get(cid, null) if r.get("order", null) is Dictionary else null
	if custom is Array:
		# The player's order; anything added since goes where the default would put it: tasks first, spells last.
		var out: Array = custom.filter(func(i): return str(i) in ids).map(func(i): return str(i))
		for t in mine:
			if str(t.id) in out:
				continue
			if str(t.get("kind", "task")) == "spell":
				out.append(str(t.id))
			else:
				out.push_front(str(t.id))
		return out
	var tasks_first: Array = mine.filter(func(t): return str(t.get("kind", "task")) != "spell")
	var spells: Array = mine.filter(func(t): return str(t.get("kind", "task")) == "spell")
	# Longest first, so the shortest runs from nearest the end; nothing to run down counts as the longest.
	spells.sort_custom(func(a, b):
		var da := int(a.get("dur", 0))
		var db := int(b.get("dur", 0))
		da = 1 << 30 if da <= 0 else da
		db = 1 << 30 if db <= 0 else db
		return da > db if da != db else int(str(a.id).substr(1)) < int(str(b.id).substr(1)))
	return (tasks_first + spells).map(func(t): return str(t.id))

## The player puts `cid`'s last hour in this order (every task id once). Returns "" or why not.
func set_rest_order(cid: String, ids: Array) -> String:
	var r := resting()
	if r.is_empty() or not cid in r.get("who", []):
		return "No rest of theirs is under way."
	var have: Array = rest_order(cid)
	var want: Array = ids.map(func(i): return str(i))
	if want.size() != have.size() or have.any(func(i): return not i in want):
		return "That order doesn't match what was done in the rest."
	if not r.get("order", null) is Dictionary:
		r.order = {}
	r.order[cid] = want
	return ""

## Seconds of `cid`'s activity that come after task `tid` in its order (how long that spell has run when the
## rest ends).
func rest_after(cid: String, tid: String) -> int:
	var order := rest_order(cid)
	var i := order.find(tid)
	if i < 0:
		return 0
	var after := 0
	for t in resting().get("tasks", []):
		if str(t.get("id", "")) in order.slice(i + 1):
			after += int(t.s)
	return after

## As the rest ends: run each spell cast in the pause down by the time that comes after it in its caster's order.
func _rest_settle_order(r: Dictionary) -> void:
	for cid in r.get("who", []):
		var c := C(str(cid))
		if c.is_empty():
			continue
		var order := rest_order(str(cid))
		if order.is_empty():
			continue
		var by_id := {}
		for t in r.get("tasks", []):
			if t.has("id"):
				by_id[str(t.id)] = t
		var spells_in := order.filter(func(i): return str(by_id[i].get("kind", "")) == "spell")
		if spells_in.is_empty():
			continue
		var after := 0
		var gone: Array = []
		for k in range(order.size() - 1, -1, -1):
			var t: Dictionary = by_id[order[k]]
			if str(t.get("kind", "")) == "spell" and after > 0:
				if _rest_run_down(c, t, ceili(after / 6.0)):
					gone.append("%s (cast %s before the end)" % [str(t.what), fmt_mmss(after)])
			after += int(t.s)
		var names: Array = spells_in.map(func(i): return str(by_id[i].what))
		log_line("[color=#c8a0ff]🌙 %s's last hour ends with %s: %s lasts from the end of the rest%s.[/color]" % [nm(c), ", then ".join(names) if names.size() <= 6 else ", ".join(names),
			names[names.size() - 1], ("; the others have run for the time after them" if names.size() > 1 else "")])
		for g in gone:
			log_line("[color=#ff9c8f]  %s had run out by the end of the rest.[/color]" % g)

## Take `rounds` off what spell task `t` left running. Returns true if it all ran out.
func _rest_run_down(caster: Dictionary, t: Dictionary, rounds: int) -> bool:
	var timed: Dictionary = t.get("timed", {})
	var any := false
	var left := false
	for pair in timed.get("eff", []):
		var o := C(str(pair[0]))
		var e := _effect_by_eid(o, str(pair[1]))
		if e.is_empty() or int(e.get("rounds", 0)) <= 0:
			continue
		any = true
		if int(e.rounds) > rounds:
			e.rounds = int(e.rounds) - rounds
			left = true
		else:
			var eid := str(pair[1])
			remove_effects_where(o, func(x): return str(x.get("eid", "")) == eid)
	var zones: Array = []
	for z in s.get("zones", []):
		if str(z.get("zid", "")) in timed.get("zones", []) and int(z.get("rounds", 0)) > 0:
			any = true
			if int(z.rounds) <= rounds:
				continue
			z.rounds = int(z.rounds) - rounds
			left = true
		zones.append(z)
	s.zones = zones
	for pair in timed.get("items", []):
		var o := C(str(pair[0]))
		for it in Inventory.list(o):
			if str(it.get("uid", "")) == str(pair[1]) and int(it.get("until", 0)) < 999999999:
				it.until = int(it.until) - rounds
				any = true
				left = left or int(it.until) > int(s.get("clock", 0))
	if not any or left:
		return false
	# All of it has run out: so has the concentration that held it.
	var sid := str(t.get("spell", ""))
	if sid != "" and str(caster.get("conc", {}).get("spell", "")) == sid:
		end_concentration(caster, true)
	return true

## "59:59" for 3599 seconds.
static func fmt_mmss(secs: int) -> String:
	return "%d:%02d" % [secs / 60, secs % 60] if secs < 3600 else "%d:%02d:%02d" % [secs / 3600, (secs / 60) % 60, secs % 60]

## A downtime task during the rest (walking a perimeter, studying, crafting...): `secs` seconds of activity
## booked against `cid`'s hour. Returns "" when done, else why not.
func rest_task(cid: String, secs: int, what: String) -> String:
	var c: Dictionary = C(cid)
	var r := resting()
	if r.is_empty():
		return "No rest is under way."
	if s.in_combat:
		return "Not in the middle of a fight."
	if c.is_empty() or not cid in r.get("who", []):
		return "%s isn't resting." % ("That creature" if c.is_empty() else nm(c))
	if secs <= 0:
		return "Give the task some time."
	if rest_spent(cid) + secs >= REST_CAST_CAP:
		return "%s has only %s left: an hour of activity would interrupt the rest." % [nm(c), fmt_mmss(rest_time_left(cid))]
	what = what.strip_edges().left(60)
	if what == "":
		what = "a task"
	_rest_spend(c, secs, what)
	log_line("[color=#c8a0ff]🌙 %s spends %s on %s (%s of the rest's 59:59 left).[/color]" % [nm(c), fmt_mmss(secs), what, fmt_mmss(rest_time_left(cid))])
	return ""

static func cast_seconds(sp: Dictionary) -> int:
	if CAST_SECONDS.has(str(sp.get("id", ""))):
		return int(CAST_SECONDS[str(sp.id)])
	match str(sp.get("casting_time", "action")):
		"minute": return 60
		"hour": return 3600
	return 6

## How long casting action `a` (spell `sp`) takes, in seconds: a ritual adds 10 minutes, the quick ritual doesn't.
static func action_cast_seconds(a: Dictionary, sp: Dictionary) -> int:
	return cast_seconds(sp) + (RITUAL_EXTRA if int(a.get("ritual", 0)) == 1 else 0)

## Why `c` casting `sp` now (taking `secs`, default its casting time) would spoil the rest in progress
## ("" if it's fine, no rest is on, or `c` isn't one of the resters).
func restcast_block(c: Dictionary, sp: Dictionary, secs := -1) -> String:
	var r := resting()
	if r.is_empty() or s.in_combat or not c.get("id", "") in r.get("who", []):
		return ""
	if secs < 0:
		secs = cast_seconds(sp)
	if rest_spent(c.id) + secs >= REST_CAST_CAP:
		return "Only %s of the rest left: an hour of activity would interrupt it" % fmt_mmss(rest_time_left(c.id))
	return ""

func short_rest() -> void:
	begin_short_rest()
	finish_rest()

## The hour of a short rest passes. Casters may cast until the DM finishes it (finish_rest).
func begin_short_rest() -> void:
	if s.in_combat:
		end_combat()
	_end_all_ropes()
	_land_all()
	# A short rest takes an hour: spells and effects of an hour or less run out (Spirit Guardians,
	# Spiritual Weapon, Shield of Faith, Bless...); 8-hour ones (Mage Armor, Aid) carry on.
	for c in all_combatants():
		if not c.conc.is_empty():
			var csp = Data.spell(str(c.conc.get("spell", "")))
			if csp.is_empty() or int(csp.get("duration_rounds", 0)) <= 600:
				end_concentration(c, true)
	for c in all_combatants():
		remove_effects_where(c, func(e): return int(e.get("rounds", 0)) <= 600 or e.get("cond", "") == "prone")
	s.zones = s.zones.filter(func(z): return int(z.get("rounds", 0)) <= 0 or int(z.get("rounds", 0)) > 600)
	var who: Array = []
	for c in all_combatants():
		if alive(c):
			who.append(c.id)
	# A stable creature at 0 HP, or one knocked out, regains 1 hit point after 1d4 hours (PHB p.197-198): within
	# the short rest's hour on a roll of 1. It wakes too late to count as rested.
	for c in all_combatants():
		if alive(c) and int(c.hp) <= 0 and not c.get("death", {}).get("dead", false) \
				and (c.get("death", {}).get("stable", false) or knocked_out(c)) and Dice.d(4) == 1:
			remove_effects_where(c, func(e): return e.get("tag", "") == "knocked_out")
			c.hp = 1
			c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			log_line("%s comes to with 1 hit point." % nm(c))
	s.clock = int(s.get("clock", 0)) + 600  # an hour
	s.resting = {"kind": "short", "cast_s": 0, "who": who, "spent": {}, "tasks": []}
	_sweep_summons()   # a Phantom Steed's hour is up
	purge_gone(true)
	log_line("[color=#8fd0ff]The party settles down for a short rest.[/color]")

## Time passes outside a fight without a rest (waiting, the DM moving the calendar on): `n` rounds go by,
## timed effects and spell zones run down, concentration on spells that short ends, and timed summons go.
func pass_time(n: int) -> void:
	if n <= 0 or s.in_combat:
		return
	s.clock = int(s.get("clock", 0)) + n
	WT.tick(self)   # armory chat 12: cubes run out, the smoke grows
	WM.tick(self)   # armory chat 13: candles burn down, portals fade, beans come up
	MapObjects.DIG.tick(self)   # armory chat 26: Passwall closes, frozen water thaws
	MapObjects.BLD.tick(self)   # armory chat 27: Wall of Stone sets or crumbles, lean-tos fall apart
	AF.tick(self)   # armory chat 14: the devil of the Flames comes hunting
	Inventory.FN.tick(self)   # armory chat 17: Midnight Tears wake at midnight
	for c in all_combatants():
		RR.regen(self, c, n)
		WW.regen(self, c, n)
		if not c.get("conc", {}).is_empty():
			var csp = Data.spell(str(c.conc.get("spell", "")))
			var dur := int(csp.get("duration_rounds", 0)) if csp is Dictionary else 0
			if dur > 0 and dur <= n:
				end_concentration(c, true)
		remove_effects_where(c, func(e): return int(e.get("rounds", 0)) > 0 and int(e.get("rounds", 0)) <= n)
		for e in c.get("effects", []):
			if int(e.get("rounds", 0)) > n:
				e.rounds = int(e.rounds) - n
	var zones: Array = []
	for z in s.get("zones", []):
		var zr := int(z.get("rounds", 0))
		if zr > 0 and zr <= n:
			continue
		if zr > n:
			z.rounds = zr - n
		zones.append(z)
	s.zones = zones
	_sweep_summons()
	purge_gone(true)

func _finish_short_rest(who: Array) -> void:
	for c in all_combatants():
		if not alive(c) or not c.id in who:
			continue
		for k in c.resources:
			if c.resources[k].reset == "short":
				c.resources[k].cur = c.resources[k].max
		c.pact_used = 0
		c.rr_uses = 0
		# The Third Eye lasts until a rest.
		remove_effects_where(c, func(e): return e.get("tag", "") == "third_eye")
		_frenzy_check(c)
		# Sorcerous Restoration (sorcerer 20th): 4 sorcery points back. Psionic Power: one Psionic Energy die back.
		if c.features.has("sorcerous_restoration") and c.resources.has("sorcery_points"):
			c.resources.sorcery_points.cur = mini(int(c.resources.sorcery_points.max), int(c.resources.sorcery_points.cur) + 4)
		if c.resources.has("psi_dice"):
			c.resources.psi_dice.cur = mini(int(c.resources.psi_dice.max), int(c.resources.psi_dice.cur) + 1)
		# Tireless (Deft Explorer, ranger 10th): a short rest lowers exhaustion by one level.
		if c.features.has("tireless") and exhaustion(c) > 0:
			for e in c.effects:
				if int(e.get("mods", {}).get("exhaustion", 0)) > 0:
					e.mods.exhaustion = int(e.mods.exhaustion) - 1
					if int(e.mods.exhaustion) <= 0:
						c.effects.erase(e)
					log_line("%s feels less weary (Tireless): exhaustion %d." % [nm(c), exhaustion(c)])
					break
		_rest_temp_hp(c)
		# Hit dice aren't spent automatically: each player picks how many to roll (the "Spend Hit
		# Die" actions, open until the next fight or long rest). Song of Rest adds once per rest.
		if c.has("hd_max"):
			c.hd_window = true
			c.song_due = true
			var left_n: int = 0
			for k in hit_dice_left(c):
				left_n += int(hit_dice_left(c)[k])
			if c.hp > 0 and c.hp < eff_max_hp(c) and left_n > 0:
				log_line("%s can spend hit dice to heal (%d left)." % [nm(c), left_n])
		# Arcane Recovery isn't spent automatically: the wizard may use it now (the "Recover Lv N
		# Slot" actions, until the next fight or long rest) or save it for a later short rest.
		if c.features.has("arcane_recovery") and res_left(c, "arcane_recovery") > 0:
			c.arcane_budget = ceili(c.class_levels.get("wizard", 1) / 2.0) + Inventory.TC.recovery_bonus(c)
			log_line("%s can use Arcane Recovery to regain up to %d levels of spell slots." % [nm(c), c.arcane_budget])
		if c.features.has("natural_recovery") and res_left(c, "natural_recovery") > 0:
			c.nature_budget = ceili(c.class_levels.get("druid", 2) / 2.0)
			log_line("%s can use Natural Recovery to regain up to %d levels of spell slots." % [nm(c), c.nature_budget])
	log_line("[color=#8fd0ff]The party takes a short rest.[/color]")
	# Attunement changes queued for a rest (Inventory).
	Inventory.rest_attunements(self)

## End the rest in progress: the party recovers. Returns false when no rest is on.
func finish_rest() -> bool:
	var r := resting()
	if r.is_empty():
		return false
	# The casting order of the last hour: each spell has run for the time after it.
	_rest_settle_order(r)
	_sweep_summons()
	s.resting = {}
	if str(r.get("kind", "")) == "short":
		_finish_short_rest(r.get("who", []))
	else:
		_finish_long_rest(r.get("who", []))
	return true

## The DM calls off the rest in progress (an ambush, an hour of travel...): the hours spent are gone, nobody
## recovers anything.
func interrupt_rest() -> bool:
	if resting().is_empty():
		return false
	s.resting = {}
	for c in all_combatants():
		if c.get("prep_new", false):
			c.erase("prep_new")
			c.erase("prep_open")
	log_line("[color=#ff9c8f]The rest is interrupted: no benefit from it.[/color]")
	return true

## Creatures `ids` fall `feet` feet (PHB p.183): 1d6 bludgeoning per 10 ft, 20d6 at most, and they land prone
## unless they avoid the damage. Feather Fall (reaction, 60 ft, up to five falling creatures) is offered first:
## to each faller who knows it, then to anyone on its side within 60 ft. Returns the ids that floated down.
# ================================================================ flying up and down (PHB p.191)
# A creature with a flying speed can rise and sink: every foot up or down costs a foot of its movement, and leaving
# a foe's reach that way provokes an opportunity attack like walking away. Up in the air (see EngineBase "altitude")
# reach, range and areas count the height. "If a flying creature is knocked prone, has its speed reduced to 0, or
# is otherwise deprived of the ability to move, the creature falls, unless it has the ability to hover or it is
# being held aloft by magic, such as by the fly spell." So a creature on the Fly spell can lie prone in mid-air
# (attacks within 5 ft get advantage, from farther off disadvantage) and stays up; a bird knocked prone drops.

## Has a flying speed it can use right now (Earthbind and shapes without wings take it away).
func can_fly_now(c: Dictionary) -> bool:
	if mod_any(c, "no_fly"):
		return false
	return (int(c.get("fly", 0)) > 0 and c.get("form", {}).is_empty()) or mod_sum(c, "fly") > 0 or stormborn_flies(c)

## Stays up when prone, held or stopped: it hovers (beholders, will-o'-wisps, ghosts, a spirit's flight) or magic
## holds it aloft (the Fly spell and other magical flight from an effect). Wings (bird, Dragon Wings) don't.
func held_aloft(c: Dictionary) -> bool:
	if c.get("hover", false) or has_tag(c, "hover"):
		return true
	for e in c.get("effects", []):
		if e.get("hover", false) or e.get("levitate", false):
			return true
		if float(e.get("mods", {}).get("fly", 0)) > 0 and not str(e.get("tag", "")) in ["wings"]:
			return true
	return false

## Held up by Levitate.
func levitating(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if e.get("levitate", false):
			return true
	return false

## Why `c` would drop out of the sky now ("" = it stays up).
func fall_reason(c: Dictionary) -> String:
	if levitating(c):
		return ""
	if not can_fly_now(c):
		return "no longer able to fly"
	if held_aloft(c):
		return ""
	if has_cond(c, "prone"):
		return "knocked prone"
	if is_incapacitated(c) or int(c.get("hp", 0)) <= 0:
		return "unable to move"
	if has_cond(c, "grappled") or has_cond(c, "restrained") or eff_speed(c) <= 0 \
			or (s.in_combat and c.get("turn", {}) is Dictionary and c.get("turn", {}).get("speed_zero", false)):
		return "speed reduced to 0"
	return ""

## The creature that rises or sinks when `c` flies up or down: itself, or the mount it steers ({} = can't).
func _alt_mover(c: Dictionary) -> Dictionary:
	if c.has("mount") and not mount_of(c).is_empty():
		return steers(c)
	return c

## Feet of movement it costs to fly from the current height to `to` (crawling while prone doubles it).
func fly_alt_cost(c: Dictionary, to: int) -> int:
	var m: Dictionary = _alt_mover(c)
	if m.is_empty():
		return 0
	var ft: int = absi(to - alt(m))
	return ft * 2 if _crawling(m) else ft

## The "Fly Up / Down" action: pick a height; the choices list what the movement left pays for.
func _fly_alt_action(c: Dictionary) -> Dictionary:
	var m: Dictionary = _alt_mover(c)
	if m.is_empty() or (not can_fly_now(m) and alt(m) <= 0):
		return {}
	var now: int = alt(m)
	var left: int = move_left(c)
	var top: int = alt_max()
	var marks: Array = [0, 5, 10, 15, 20, 25, 30, 40, 50, 60, 80, 100, 120, 150, 200, 300, 500]
	for k in [now - 5, now + 5, now - 10, now + 10]:
		if not k in marks:
			marks.append(k)
	marks.sort()
	var choices: Array = []
	for h in marks:
		if h < 0 or h > top or h == now:
			continue
		var cost: int = fly_alt_cost(c, h)
		if s.in_combat and cost > left:
			continue
		var label: String = "Land" if h == 0 else ("Fly up to %d ft" % h if h > now else "Fly down to %d ft" % h)
		choices.append([str(h), label + ("  (%d ft of movement)" % cost if s.in_combat else "")])
	var desc: String = "You are %s. A flying creature can rise and sink: each foot up or down costs a foot of movement. Up in the air, height counts toward reach and range: 10 ft up, a creature with a 5-ft reach can't hit you in melee, and flying up out of a foe's reach provokes an opportunity attack.%s If you're knocked prone, held or stopped while up, you fall unless you hover or magic holds you aloft (the Fly spell)." % [
		("on the ground" if now <= 0 else "%d ft up" % now), (" The ceiling here is 20 ft (up to %d ft)." % top) if top < ALT_MAX_OPEN else ""]
	var a = _act("fly_alt", "Fly Up / Down", "basic", "free", "self", 0, desc,
		{"cat": "basic", "choices": choices, "choice_key": "alt", "choice_title": "Fly to what height? (now %s)" % ("on the ground" if now <= 0 else "%d ft" % now), "alt_now": now})
	if not can_fly_now(m):
		a.enabled = false
		a.reason = "You can't fly right now"
	elif has_cond(m, "prone") and not held_aloft(m):
		a.enabled = false
		a.reason = "Stand up first"
	elif s.in_combat and (has_cond(m, "grappled") or has_cond(m, "restrained") or left <= 0):
		a.enabled = false
		a.reason = "Your speed is 0" if eff_speed(m) <= 0 or has_cond(m, "grappled") or has_cond(m, "restrained") else "No movement left"
	elif choices.is_empty():
		a.enabled = false
		a.reason = "No movement left"
	return a

## Fly `c` (or the mount it steers) to `to` feet up. Pays the movement, and foes whose reach it leaves get their
## opportunity attacks first (a Sentinel hit stops it where it is). Returns false if it couldn't.
func fly_to_alt(c: Dictionary, to: int) -> bool:
	var m: Dictionary = _alt_mover(c)
	if m.is_empty() or not can_fly_now(m):
		return false
	# Prone on wings alone: no taking off until it stands (magic or hovering lets it crawl through the air).
	if has_cond(m, "prone") and not held_aloft(m):
		return false
	to = clampi(to, 0, alt_max())
	var now: int = alt(m)
	if to == now:
		return true
	var cost: int = fly_alt_cost(c, to)
	if s.in_combat:
		if has_cond(m, "grappled") or has_cond(m, "restrained") or cost > move_left(c):
			return false
		if not m.get("turn", {}).is_empty() and m.turn.get("speed_zero", false):
			return false
	_opportunity_attacks(m, m.pos, m.pos, now, to)
	if not alive(m) or int(m.hp) <= 0 or (s.in_combat and m.get("turn", {}).get("speed_zero", false)):
		settle_fliers()
		return false
	if s.in_combat and m.get("turn", {}) is Dictionary and not m.turn.is_empty():
		m.turn.moved = int(m.turn.get("moved", 0)) + cost
	m.alt = to
	if to <= 0:
		m.erase("alt")
	log_line("%s %s." % [nm(m), "lands" if to <= 0 else ("flies up to %d ft" % to if to > now else "flies down to %d ft" % to)])
	float_text(m.id, "Landed" if to <= 0 else "%d ft up" % to, "#8fd0ff")
	sync_move(m)
	if m != c:
		sync_move(c)
	settle_fliers()
	return true

## Fliers that can't stay up come down: hovering and magic keep a creature aloft through prone, grapples and the
## like; wings don't (PHB p.191). The dead just drop. Above a low ceiling they bump down to it. Runs after every
## action, move and turn.
func settle_fliers() -> void:
	var top: int = alt_max()
	for c in all_combatants():
		var z: int = int(c.get("alt", 0))
		if z <= 0:
			continue
		if c.get("dead", false) or not alive(c):
			c.erase("alt")
			continue
		if z > top:
			c.alt = top
			z = top
		# Levitate over: "the target floats gently to the ground" (unless it can fly on its own).
		if c.get("lev_alt", false) and not levitating(c):
			c.erase("lev_alt")
			if not can_fly_now(c):
				c.erase("alt")
				log_line("%s floats gently to the ground." % nm(c))
				continue
		var why: String = fall_reason(c)
		if why == "":
			continue
		c.erase("alt")
		log_line("[color=#ff9c8f]%s is %s %d ft up and falls![/color]" % [nm(c), why, z])
		var rider: Dictionary = rider_of(c) if c.has("rider") else {}
		var ids: Array = [c.id]
		if not rider.is_empty():
			ids.append(rider.id)
		fall(ids, z, true)

## Everyone settles on the ground for a rest (before spells that kept them up run out).
func _land_all() -> void:
	for c in all_combatants():
		c.erase("alt")

## Can `f` stay aloft when the ground goes: a flying speed, and free to use it.
func _flies_clear(f: Dictionary) -> bool:
	var flying: bool = (int(f.get("fly", 0)) > 0 and f.get("form", {}).is_empty()) or mod_sum(f, "fly") > 0 or stormborn_flies(f)
	return flying and alive(f) and int(f.get("hp", 0)) > 0 and not is_incapacitated(f) \
		and not has_cond(f, "prone") and not has_cond(f, "restrained") and not has_cond(f, "grappled")

## no_fly: they are falling because they can't fly (out of the sky), so flying clear isn't on offer.
func fall(ids: Array, feet: int, no_fly := false) -> Array:
	var fallers: Array = []
	for id in ids:
		var f: Dictionary = C(str(id))
		if not f.is_empty() and not f.get("dead", false) and not f in fallers:
			fallers.append(f)
	var dice: int = mini(20, feet / 10)
	if fallers.is_empty() or dice <= 0:
		if not fallers.is_empty():
			log_line("%s: a drop of %d ft is too short to hurt." % [", ".join(fallers.map(func(f): return nm(f))), maxi(0, feet)])
		return []
	var floated: Dictionary = {}
	var casters: Array = fallers.duplicate()
	for p in all_combatants():
		if not p in casters:
			casters.append(p)
	for p in casters:
		if floated.size() >= fallers.size():
			break
		if not fix_ready(p, "feather_fall"):
			continue
		var saved: Array = fallers.filter(func(f): return not floated.has(f.id) and (f.id == p.id or (not hostile(p, f) and dist(p, f) <= 60)))
		# The caster comes first, then whoever is closest; five creatures at most.
		saved.sort_custom(func(x, y): return (x.id == p.id) or (y.id != p.id and dist(p, x) < dist(p, y)))
		saved = saved.slice(0, 5)
		if saved.is_empty():
			continue
		var names: String = ", ".join(saved.map(func(f): return str(f.name)))
		if not fix_use(p, "feather_fall", true, "%s %s falling %d ft (%dd6 damage). Cast Feather Fall? Up to five falling creatures within 60 ft float down unhurt." % [
				names, "is" if saved.size() == 1 else "are", feet, dice]):
			continue
		pay_reaction_spell(p, "feather_fall")
		use_reaction(p)
		log_line("%s casts [b][color=#c8a0ff]Feather Fall[/color][/b]: %s float%s gently down." % [nm(p), names, "s" if saved.size() == 1 else ""])
		sfx("cast", p.id)
		for f in saved:
			floated[f.id] = true
	for f in fallers:
		# A Ring of Feather Falling (or Air Elemental Command): 60 feet a round, no harm.
		if not floated.has(f.id) and f.get("tags", {}).has("feather_ring"):
			floated[f.id] = true
			log_line("%s's ring slows the fall: %s float%s gently down." % [nm(f), nm(f), "s"])
		if floated.has(f.id):
			float_text(f.id, "Feather Fall", "#c8a0ff")
			continue
		# A creature that can fly just stays in the air (unless it is prone, held or can't act).
		if not no_fly and _flies_clear(f):
			log_line("%s flies clear of the drop." % nm(f))
			float_text(f.id, "Flies", "#8fd0ff")
			continue
		var r: Dictionary = Dice.roll("%dd6" % dice)
		var amount: int = int(r.total)
		log_line("%s falls %d ft: %dd6 = %d bludgeoning." % [nm(f), feet, dice, amount])
		# Slow Fall (monk 4th): a reaction cuts the damage by five times the monk level.
		if f.get("features", {}).has("slow_fall") and can_react(f) and amount > 0:
			use_reaction(f)
			var cut: int = 5 * int(f.get("class_levels", {}).get("monk", 4))
			amount = maxi(0, amount - cut)
			log_line("  %s slows the fall (Slow Fall): -%d damage." % [nm(f), cut])
		var took: int = apply_damage(f, [{"amount": amount, "type": "bludgeoning"}], {}, {"fall": true}) if amount > 0 else 0
		if took > 0 and not f.get("dead", false) and not has_cond(f, "prone"):
			add_effect(f, {"name": "Prone", "cond": "prone", "src": f.id, "rounds": 99, "tick_cid": f.id})
			log_line("  %s lands prone." % nm(f))
	return floated.keys()

## Hit dice still unspent, by die size ("10": count).
func hit_dice_left(c: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var used: Dictionary = c.get("hd_used", {})
	for k in c.get("hd_max", {}):
		out[k] = maxi(0, int(c.hd_max[k]) - int(used.get(k, 0)))
	return out

## Short rest: spend hit dice (largest first, or only `size` if given) while the creature is hurt.
## Each die heals its roll + CON modifier (at least 0; Durable makes it at least twice the CON
## modifier). Song of Rest adds its die once per rest, the first time any hit die is spent.
## `max_dice` < 0 means no limit. Returns HP regained.
func spend_hit_dice(c: Dictionary, max_dice := -1, size := 0) -> int:
	if not c.has("hd_max"):
		return 0
	if not c.get("hd_used", null) is Dictionary:
		c.hd_used = {}
	var gained = 0
	var spent = 0
	var conm: int = int(c.mods.get("con", 0))
	while c.hp < eff_max_hp(c) and (max_dice < 0 or spent < max_dice):
		var die = 0
		var left = hit_dice_left(c)
		for k in left:
			if int(left[k]) > 0 and int(k) > die and (size <= 0 or int(k) == size):
				die = int(k)
		if die == 0:
			break
		c.hd_used[str(die)] = int(c.hd_used.get(str(die), 0)) + 1
		spent += 1
		var r: int = Dice.d(die)
		# Potion of Vitality (armory chat 8): for 24 hours every Hit Die heals its most.
		if has_tag(c, "vitality"):
			r = die
		var amt: int = maxi(0, r + conm)
		# Periapt of Wound Closure: hit dice heal twice as much.
		if c.get("tags", {}).has("wound_closure"):
			amt *= 2
		if c.get("feats", []).has("durable"):
			amt = maxi(amt, 2 * conm)
		gained += heal_creature(c, amt, c, "hit die d%d: %d%s" % [die, r, Rules.fmt_mod(conm)])
	# Sanctuary Vessel (Genie 10th): after a rest in the vessel, the first Hit Dice spent heal the genie warlock's
	# proficiency bonus more.
	if spent > 0 and int(c.get("vessel_hd", 0)) > 0:
		var vb: int = int(c.vessel_hd)
		c.erase("vessel_hd")
		if c.hp < eff_max_hp(c):
			gained += heal_creature(c, vb, c, "Sanctuary Vessel")
	if spent > 0 and c.get("song_due", true):
		c.song_due = false
		var bard: Dictionary = {}
		for o in allies_of(c):
			if o.features.has("song_of_rest") and alive(o) and o.hp > 0:
				bard = o
		if not bard.is_empty() and c.hp < eff_max_hp(c):
			var bl: int = int(bard.class_levels.get("bard", 2))
			var sd: int = 6 if bl < 9 else (8 if bl < 13 else (10 if bl < 17 else 12))
			gained += heal_creature(c, Dice.d(sd), bard, "Song of Rest")
	Inventory.TC.after_hit_dice(self, c, spent)   # Bloodwell Vial
	return gained

## A rest is at least as long as Rope Trick's hour.
func _end_all_ropes() -> void:
	for r in ropes().duplicate():
		end_rope(str(r.src))

## What simply waiting `rounds` does to `c`, rested or not: shorter spells and effects run out
## (a 0-HP creature stays prone), Aid's boost ends, temporary hit points fade.
func _rest_time_passes(c: Dictionary, rounds: int) -> void:
	c.max_hp = int(c.max_hp) - int(c.get("aid_bonus", 0))
	c.aid_bonus = 0
	c.temp_hp = 0
	c.effects = c.effects.filter(func(e): return int(e.get("rounds", 0)) > rounds or (e.get("cond", "") == "prone" and int(c.hp) <= 0))
	if not c.conc.is_empty():
		end_concentration(c, true)
	c.form = {}

func long_rest() -> void:
	begin_long_rest()
	finish_rest()

## The eight hours of a long rest pass: spells and effects of 8 hours or less run out. Casters may cast until
## the DM finishes it (finish_rest).
func begin_long_rest() -> void:
	if s.in_combat:
		end_combat()
	_end_all_ropes()
	_land_all()
	var who: Array = []
	for c in all_combatants():
		if c.death.dead or c.dead:
			continue
		# A creature needs at least 1 hit point at the start of a long rest to benefit from it (PHB
		# p.186). The eight hours still pass: spells and effects run out. A stable creature at 0 HP
		# regains 1 hit point within 1d4 hours (PHB p.197), but too late to count as rested.
		if int(c.hp) <= 0:
			_rest_time_passes(c, 4800)
			if c.death.get("stable", false) or knocked_out(c):
				remove_effects_where(c, func(e): return e.get("tag", "") == "knocked_out")
				c.hp = 1
				c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
				log_line("%s wakes with 1 hit point but gets no benefit from the long rest (it started at 0 HP)." % nm(c))
			else:
				log_line("[color=#ff9c8f]%s is dying at 0 HP and gets no benefit from the long rest.[/color]" % nm(c))
			continue
		who.append(c.id)
		# A new day's spells: a player's character may change its prepared list once, from now (the restcasting
		# pause) until it does. prep_new marks a chance this rest gave, taken back if the rest is interrupted.
		if c.get("kind", "") == "pc" and (not c.get("prep_open", false) or c.has("prep_swap")) and prepares_spells(c):
			c.prep_open = true
			c.prep_new = true
			c.erase("prep_swap")   # a long rest opens the whole list again (armory chat 17)
		# Aid's 8-hour max HP boost is gone after a long rest.
		c.max_hp = int(c.max_hp) - int(c.get("aid_bonus", 0))
		c.aid_bonus = 0
		c.temp_hp = 0
		c.effects = c.effects.filter(func(e): return int(e.get("rounds", 0)) > 4800 and e.get("cond", "") != "prone")
		c.conc = {}
		c.form = {}
		c.ward = 0
		c.erase("carceri")   # Chains of Carceri may bind the same creature again
		c.erase("companion_lost")   # a Beast Master bonds with a new beast
	s.zones = []
	s.clock = int(s.get("clock", 0)) + 4800  # eight hours
	s.resting = {"kind": "long", "cast_s": 0, "who": who, "spent": {}, "tasks": []}
	_sweep_summons()   # timed summons (a Phantom Steed, Tiny Servants) have run out
	purge_gone(true)
	log_line("[color=#8fd0ff]The party settles in for a long rest.[/color]")
	var preparers: Array = all_combatants().filter(func(c): return c.id in who and c.get("prep_open", false)).map(func(c): return nm(c))
	if not preparers.is_empty():
		log_line("[color=#c8a0ff]📖 A new day's spells: %s may change the prepared list once (the 📖 Prepare button).[/color]" % ", ".join(preparers))

func _finish_long_rest(who: Array) -> void:
	for c in all_combatants():
		if c.death.dead or c.dead or not c.id in who or int(c.hp) <= 0:
			continue
		# Harm's cut to the hit point maximum lasts until a long rest.
		c.max_hp = int(c.max_hp) + int(c.get("max_hp_cut", 0))
		c.max_hp_cut = 0
		c.rr_uses = 0
		_frenzy_check(c)
		# Regain spent hit dice up to half the character's total (at least one), largest dice first.
		if c.get("hd_used", null) is Dictionary and c.has("hd_max"):
			var total_hd = 0
			for k in c.hd_max:
				total_hd += int(c.hd_max[k])
			var back: int = maxi(1, total_hd / 2)
			var sizes: Array = c.hd_used.keys()
			sizes.sort_custom(func(x, y): return int(x) > int(y))
			for k in sizes:
				var n: int = mini(back, int(c.hd_used[k]))
				c.hd_used[k] = int(c.hd_used[k]) - n
				back -= n
		c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		for k in c.resources:
			c.resources[k].cur = c.resources[k].max
		# Divine Intervention: after the deity answered, seven days (long rests) before it can be asked again.
		if int(c.get("di_wait", 0)) > 0:
			c.di_wait = int(c.di_wait) - 1
		# Read Thoughts can be tried again on creatures that resisted it.
		c.erase("rt_immune")
		# Instinctive Charm can be tried again on attackers that shook it off; the Third Eye closes.
		c.erase("ic_immune")
		remove_effects_where(c, func(e): return e.get("tag", "") == "third_eye")
		# One with the Word: spells burned out of the spellbook come back after their count of long rests.
		if c.get("word_lost", null) is Dictionary:
			var back: PackedStringArray = []
			for sid in c.word_lost.keys():
				c.word_lost[sid] = int(c.word_lost[sid]) - 1
				if int(c.word_lost[sid]) <= 0:
					c.word_lost.erase(sid)
					back.append(str(Data.spell(str(sid)).get("name", sid)))
			if not back.is_empty():
				log_line("The ink returns to %s's spellbook: %s." % [nm(c), ", ".join(back)])
			if c.word_lost.is_empty():
				c.erase("word_lost")
		# Spell Thief: stolen spells fade after about 8 hours.
		for sid in c.get("stolen_spells", []):
			for e in c.get("casting", []):
				if str(e.get("class", "")) == "rogue":
					e.spells.erase(sid)
		c.erase("stolen_spells")
		# Tranquility (Open Hand 11th): the rest ends under a Sanctuary that lasts until the next long rest, or until
		# the monk attacks or casts a spell at an enemy.
		remove_effects_where(c, func(e): return e.get("tranquility", false))
		if c.features.has("tranquility"):
			add_effect(c, {"name": "Tranquility (Sanctuary)", "tag": "sanctuary", "tranquility": true, "dc": int(c.vals.get("ki_dc", 10)), "src": c.id, "rounds": 99999, "tick_cid": "none"})
			log_line("%s rises from the rest wrapped in calm (Tranquility: Sanctuary, WIS save DC %d)." % [nm(c), int(c.vals.get("ki_dc", 10))])
		# Death's Friend (Phantom 17th): a long rest with no soul trinket ends with one.
		if c.features.has("deaths_friend") and int(c.get("soul_trinkets", 0)) <= 0:
			c.soul_trinkets = 1
			log_line("%s wakes holding a soul trinket (Death's Friend)." % nm(c))
		# Emissary of Redemption: a long rest restores the protection against everyone.
		c.erase("redeem_off")
		for i in c.slots_used.size():
			c.slots_used[i] = 0
		c.pact_used = 0
		# Dawn: wands regain charges, a pearl of power can be used again (Inventory).
		Inventory.dawn(c)
		# A long rest (with food and drink) removes one level of exhaustion. With food and water tracked (calendar),
		# the character eats and drinks now if it hasn't today, and without either the level stays.
		var fed: bool = GameCalendar.FOOD.rest_fed(self, c)
		if not fed and exhaustion(c) > 0:
			log_line("[color=#ffd166]%s has had nothing to eat or drink today: the rest takes off no exhaustion.[/color]" % nm(c))
		elif fed and remove_exhaustion_level(c):
			log_line("%s shakes off a level of exhaustion (%d left)." % [nm(c), exhaustion(c)])
			# A northfolk mead hall (Adventure towns): a rest there takes off one more.
			if Adventure.at_mead_hall(s, c) and remove_exhaustion_level(c):
				log_line("The mead hall's fire and fare do %s good: another level of exhaustion gone (%d left)." % [nm(c), exhaustion(c)])
		# Full hit points, counting an Aid cast during the rest.
		c.hp = eff_max_hp(c)
		# An Arcane Ward made while resting stays up, and can be made again.
		c.ward_made = false
		c.erase("bolster_slot")      # Bolstering Magic can give this creature a slot back again
		c.erase("crescendo_left")
		c.legendary_res = 3 if c.tags.has("legendary_resistance") else 0
		c.erase("arcane_budget")
		c.erase("nature_budget")
		c.erase("hd_window")
		c.erase("prep_new")
		# A new day: Portent dice, the Cosmic Omen, Celestial Resilience.
		roll_portent(c)
		c.erase("omen")
		_rest_temp_hp(c)
		# Bastion of Law lasts until the sorcerer's long rest; Experimental Elixirs lose their magic and new ones brew.
		for o in all_combatants():
			remove_effects_where(o, func(e): return e.get("tag", "") == "bastion" and str(e.get("src", "")) == str(c.id))
		_brew_elixirs(c)
		# Limited Wish (Genie 14th): 1d4 long rests before it can be used again.
		if int(c.get("wish_wait", 0)) > 0:
			c.wish_wait = int(c.wish_wait) - 1
			if int(c.wish_wait) > 0 and c.resources.has("limited_wish"):
				c.resources.limited_wish.cur = 0
			else:
				c.erase("wish_wait")
		c.erase("vessel_hd")
	log_line("[color=#8fd0ff]The party takes a long rest and recovers fully.[/color]")
	# Accursed Specter: the specter serves until its warlock's next long rest.
	for o in all_combatants():
		if str(o.get("accursed", "")) != "" and str(o.accursed) in who and not o.get("gone", false):
			_vanish(o, "%s's specter slips away to the afterlife (Accursed Specter)." % nm(C(str(o.accursed))))
	# Master Scrivener: last rest's scrolls fade, a new one can be written (Crafting).
	Crafting.scrivener_rest(self, who)
	# Attunement changes queued for a rest (Inventory).
	Inventory.rest_attunements(self)
	# Armory chat 14: a sentient item at odds with its wielder; an artifact's weariness.
	for c in all_combatants():
		if c.id in who and alive(c):
			CS.long_rest(self, c)
			AF.long_rest(self, c)

# ---------------------------------------------------------------- light and darkness spells (see Lighting)

## Light / Continual Flame: something the touched creature holds or wears sheds bright light 20 ft and dim
## light 20 ft more. Casting Light again ends the earlier one (Continual Flame lasts until dispelled).
func _sp_light_spell(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var t: Dictionary = targets[0] if not targets.is_empty() else c
	var li: Dictionary = cbd.get("light", {"bright": 20, "ft": 40})
	if sp.id == "light":
		for o in all_combatants():
			remove_effects_where(o, func(e): return str(e.get("spell", "")) == "light" and str(e.get("src", "")) == c.id)
	add_effect(t, {"name": sp.name, "spell": sp.id, "src": c.id, "light_ft": int(li.get("ft", 40)), "light_bright": int(li.get("bright", 20)),
		"light_level": int(ctx.slot), "rounds": maxi(1, int(sp.get("duration_rounds", 600))), "tick_cid": c.id, "tick_on": "end"})
	log_line("  Something %s carries glows: bright light %d ft, dim light %d ft more." % [nm(t), int(li.get("bright", 20)), int(li.get("ft", 40)) - int(li.get("bright", 20))])
	return true

## Darkness: magical darkness that darkvision can't pierce. Its area dispels light from spells of 2nd level
## or lower that it overlaps (Light, Continual Flame, Dancing Lights, Flaming Sphere).
func _sp_darkness(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	_generic_spell(c, sp, cbd, targets, ctx)
	var cells: Array = []
	for z in s.zones:
		if str(z.get("src", "")) == c.id and str(z.get("spell", "")) == sp.id:
			cells = z.cells
	for name in Lighting.darkness_dispels(self, cells):
		log_line("  The darkness snuffs out %s." % name)
	return true

## Daylight: bright light 60 ft and dim light 60 ft more from a point; it dispels magical darkness of 3rd
## level or lower that its area overlaps.
func _sp_daylight(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var n := Lighting.daylight_dispels(self, ctx.cell, 60)
	_generic_spell(c, sp, cbd, targets, ctx)
	if n > 0:
		log_line("  The daylight dispels %s." % ("the magical darkness" if n == 1 else "%d areas of magical darkness" % n))
	return true

## Darkvision: a touched willing creature sees in the dark out to 60 ft for 8 hours.
func _sp_darkvision_spell(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var t: Dictionary = targets[0] if not targets.is_empty() else c
	if Lighting.sense_ft(t, "darkvision") >= 60:
		log_line("  %s already sees 60 ft in the dark." % nm(t))
	add_effect(t, {"name": sp.name, "spell": sp.id, "src": c.id, "senses": "darkvision 60 ft",
		"rounds": maxi(1, int(sp.get("duration_rounds", 4800))), "tick_cid": c.id, "tick_on": "end"})
	log_line("  %s can see in the dark (darkvision 60 ft)." % nm(t))
	return true

# ================================================================ companions & mounts
#
# Summoned bestiary creatures (CombatantFactory.summoned): a familiar, a paladin's steed, a Phantom Steed and
# anything else a spell brings in with combat.special "summon". They are "summon" combatants run by the
# caster's player. Flags on the creature:
#   own_init      rolls its own initiative (a familiar) instead of acting right after its summoner
#   no_attack     can't attack (a familiar); every other action is open to it
#   vanishes      leaves no body at 0 hit points: it is taken off the map (`gone`, see purge_gone)
#   dismissable   its summoner can send it away with an action
#   summon_group  it ends with the marker effect of that group (a timed spell: see _sweep_summons)
#   conc_summon   it ends with the caster's concentration
#   familiar / steed / phantom   what it is, for the rules below
# A dismissed familiar waits in the caster's own record (c.pocket_familiar), so it is saved with the character.
#
# Mounted combat (PHB p.198). rider.mount is the mount's id and mount.rider the rider's. The rider shares the
# mount's space (EngineBase.occupied_cells, creature_at) and its `pos` is kept on the mount's.
#   Mounting or dismounting costs half the rider's speed, once per turn. The mount must be a willing creature
#   within 5 ft and at least one size larger.
#   A controlled mount (mount_mode "controlled", the default) has no turn of its own: it moves on the rider's
#   turn as the rider directs (moving the rider moves the mount, at the mount's speed), and its action can only
#   be Dash, Disengage or Dodge (the rider's "<mount>: ..." actions).
#   An independent mount keeps its own place in the initiative and acts as it likes; the rider is carried.
#   Forced off: a rider knocked prone, or whose mount is moved against its will, makes a DC 10 DEX save or
#   falls prone within 5 ft. When the mount is knocked prone or drops, the rider uses its reaction to land on
#   its feet, or else falls prone.

const MOUNT_SAVE_DC := 10
## A mount this clever can be left to act on its own (a paladin's steed has INT 6 at least).
const INDEPENDENT_INT := 6

# ---------------------------------------------------------------- summoning

## The forms a summoning spell offers: combat.summon.forms, less any the bestiary doesn't have. A Pact of the
## Chain warlock's Find Familiar also offers the imp, pseudodragon, quasit and sprite (PHB p.107).
const CHAIN_FORMS := ["imp", "pseudodragon", "quasit", "sprite"]
func summon_forms(sp: Dictionary, caster: Dictionary = {}) -> Array:
	var cb = sp.get("combat", null)
	var sd = cb.get("summon", null) if cb is Dictionary else null
	if not sd is Dictionary:
		return []
	var forms: Array = (sd.get("forms", []) as Array).duplicate()
	if str(sp.get("id", "")) == "find_familiar" and str(caster.get("pact_boon", "")) == "chain":
		for mid in CHAIN_FORMS:
			if not mid in forms:
				forms.append(mid)
	return forms.filter(func(mid): return not Data.monster(str(mid)).is_empty())

## "Owl: Tiny, AC 11, HP 1, 5 ft, fly 60 ft, darkvision 120 ft" for the form picker.
func summon_form_label(mid: String, sd: Dictionary) -> String:
	var m: Dictionary = Data.monster(mid)
	var speed: int = int(sd.get("speed", m.get("speed", 30)))
	var bits: PackedStringArray = [str(m.get("size", "medium")).capitalize(), "AC %d" % int(m.get("ac", 10)), "HP %d" % int(m.get("hp", 1)), "%d ft" % speed if speed > 0 else "water only"]
	if int(m.get("fly", 0)) > 0:
		bits.append("fly %d ft" % int(m.fly))
	for k in ["swim", "climb"]:
		if int(m.get(k, 0)) > 0:
			bits.append("%s %d ft" % [k, int(m[k])])
	for sense in ["darkvision", "blindsight"]:
		var ft: int = Lighting.sense_ft({"senses": str(m.get("senses", ""))}, sense)
		if ft > 0:
			bits.append("%s %d ft" % [sense, ft])
	return "%s: %s" % [str(m.get("name", mid)), ", ".join(bits)]

## Gold pieces of materials `c` must use up to cast `sp` with action `a` (0 if none: no cost_gp on the spell,
## a scroll, or a creature that keeps no purse).
## Spells that only bring a creature back to life (Warrior of the Gods).
const REVIVE_SPELLS := ["revivify", "raise_dead", "resurrection", "true_resurrection", "reincarnate"]

func spell_gold_cost(c: Dictionary, a: Dictionary, sp: Dictionary) -> int:
	if int(sp.get("cost_gp", 0)) <= 0 or str(a.get("item_uid", "")) != "" or not c.get("coins", null) is Dictionary or str(a.get("class", "")) == "limited_wish":
		return 0
	return int(sp.cost_gp)

## A costly material component the spell doesn't use up (Chromatic Orb's 50 gp diamond, Warding Bond's rings): the
## item id `c` must carry to cast `sp` and doesn't, or "". Scrolls and wands need none; neither do creatures that
## keep no inventory (monsters cast from their stat blocks).
func spell_focus_missing(c: Dictionary, a: Dictionary, sp: Dictionary) -> String:
	var fid := str(sp.get("focus_item", ""))
	if fid == "" or Data.item(fid).is_empty() or str(a.get("item_uid", "")) != "" or not c.get("inventory", null) is Array or str(a.get("class", "")) == "limited_wish":
		return ""
	# Consult the Spirits casts Augury and Clairvoyance without components.
	if str(a.get("class", "")) in ["consult", "shadow_arts"]:
		return ""
	return "" if Inventory.has_item(c, fid) else fid

## The creatures `c` has summoned that are still about (role: "familiar", "steed", "phantom" or "" for all).
func companions_of(c: Dictionary, role := "") -> Array:
	return all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(c.get("id", "?")) and not o.dead and (role == "" or o.get(role, false)))

## Bring bestiary creature `mid` into being for `c` at (or near) `at`. opts: name, role ("familiar" | "steed" |
## "phantom"), spirit (creature type), min_int, speed, own_init, no_attack, dismissable. Returns it, or {} when
## there is no room. The caller adds what makes it end (summon_group / conc_summon) and puts it in the fight
## with enter_initiative.
func summon_creature(c: Dictionary, mid: String, at: Vector2i, opts: Dictionary = {}) -> Dictionary:
	if Data.monster(mid).is_empty():
		return {}
	var o: Dictionary = CombatantFactory.summoned(new_id("s"), c, mid)
	var spot: Vector2i = _free_spot_near(at, int(o.sz), water_only(o))
	if spot.x < 0:
		return {}
	o.pos = spot
	if str(opts.get("name", "")) != "":
		o.name = str(opts.name)
	var spirit: String = str(opts.get("spirit", ""))
	if spirit != "":
		o.type = spirit
		o.summary = "%s %s spirit (%s), serving %s" % [str(o.size).capitalize(), spirit, str(Data.monster(mid).get("name", mid)).to_lower(), c.name]
	if int(opts.get("min_int", 0)) > int(o.scores.get("int", 10)):
		o.scores = o.scores.duplicate()
		o.scores["int"] = int(opts.min_int)
		o.mods = o.mods.duplicate()
		o.mods["int"] = Rules.mod(int(opts.min_int))
		if not o.get("save_bonus", {}).is_empty():
			o.save_bonus = o.save_bonus.duplicate()
			o.save_bonus["int"] = maxi(int(o.save_bonus.get("int", -5)), int(o.mods["int"]))
	if int(opts.get("speed", 0)) > 0:
		o.speed = int(opts.speed)
	var role: String = str(opts.get("role", ""))
	if role != "":
		o[role] = true
	o.own_init = bool(opts.get("own_init", role == "familiar"))
	o.no_attack = bool(opts.get("no_attack", role == "familiar"))
	o.dismissable = bool(opts.get("dismissable", true))
	# Names stay unique on the map ("Owl 2").
	var taken := {}
	for x in all_combatants():
		taken[str(x.name)] = true
	if taken.has(o.name):
		var n := 2
		while taken.has("%s %d" % [o.name, n]):
			n += 1
		o.name = "%s %d" % [o.name, n]
	s.combatants[o.id] = o
	return o

## Put freshly summoned creatures into a fight that is under way: those with own_init roll, the rest act
## right after their caster.
func enter_initiative(c: Dictionary, made: Array) -> void:
	if not s.in_combat:
		return
	var after: Array = []
	for o in made:
		if o.get("own_init", false):
			join_initiative(o)
		else:
			o.init = int(c.get("init", 0))
			after.append(o)
	_join_after_caster(c, after)

## Roll initiative for `c` and slot it into the order.
func join_initiative(c: Dictionary) -> void:
	# A controlled mount has no turn of its own (PHB p.198): its rider joins, and it moves on the rider's turn.
	if is_controlled_mount(c):
		c = rider_of(c)
	if not s.in_combat or c.id in s.order:
		return
	c.turn = new_turn(c)
	# Legendary actions come back at the start of its turn.
	if c.get("legendary", null) is Dictionary:
		c.legendary.left = int(c.legendary.get("max", 3))
	c.init = int(Dice.roll_d20(0, c.get("tags", {}).has("halfling_lucky")).roll) + int(c.get("init_bonus", 0))
	var idx: int = s.order.size()
	for i in s.order.size():
		if int(C(s.order[i]).get("init", 0)) < int(c.init):
			idx = i
			break
	s.order.insert(idx, c.id)
	if idx <= int(s.turn):
		s.turn = int(s.turn) + 1
	log_line("%s joins the fight (initiative %d)." % [nm(c), int(c.init)])

## Take `id` out of the initiative order, keeping the turn pointer on whoever is acting. (If `id` is the one
## acting, the pointer is left on the creature after it: see _advance.)
func _order_remove(id: String) -> void:
	var idx: int = s.order.find(id)
	if idx < 0:
		return
	s.order.remove_at(idx)
	if idx < int(s.turn):
		s.turn = int(s.turn) - 1

## Put `id` into the initiative order right after `after_id` (after the acting creature if that one isn't there).
func _order_insert_after(id: String, after_id: String) -> void:
	if not s.in_combat or id in s.order:
		return
	var idx: int = s.order.find(after_id)
	var ins: int = (idx if idx >= 0 else int(s.turn)) + 1
	ins = clampi(ins, 0, s.order.size())
	s.order.insert(ins, id)
	if ins <= int(s.turn):
		s.turn = int(s.turn) + 1

## Spells with combat.special "summon" (Find Familiar, Find Steed, Find Greater Steed, Phantom Steed): a
## creature from the bestiary appears at the chosen point, under the caster's player's control.
## combat.summon: {forms: [monster ids] (opts.form picks one), role, spirit: [creature types] (opts.spirit),
## count, name, min_int, speed, own_init, no_attack, dismissable}. A spell with a duration ends on its own
## (a marker on the caster); a concentration spell ends with the concentration; the rest last until the
## creature drops or is dismissed. Casting a familiar, steed or Phantom Steed again replaces the one before.
func _sp_summon(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var sd: Dictionary = cbd.get("summon", {})
	var forms: Array = summon_forms(sp, c)
	var form: String = str(ctx.opts.get("form", ""))
	if not form in forms:
		form = str(forms[0]) if not forms.is_empty() else ""
	if form == "":
		log_line("  Nothing answers the call.")
		return true
	var role: String = str(sd.get("role", ""))
	var kinds: Array = sd.get("spirit", [])
	var spirit: String = str(ctx.opts.get("spirit", ""))
	if not spirit in kinds:
		spirit = str(kinds[0]) if not kinds.is_empty() else ""
	# One familiar, one bonded steed, one Phantom Steed per caster: the old one goes (a familiar "adopts a new
	# form"; a steed comes back whole).
	if role != "":
		for old in companions_of(c, role):
			_vanish(old, "")
		c.erase("pocket_" + role)
		purge_gone()
	var conc: bool = bool(sp.get("concentration", false))
	var rounds: int = int(sp.get("duration_rounds", 0))
	var group: String = new_id("g") if rounds > 0 and not conc else ""
	var made: Array = []
	for i in maxi(1, int(sd.get("count", 1))):
		var o: Dictionary = summon_creature(c, form, ctx.cell, {"name": str(sd.get("name", "")), "role": role, "spirit": spirit,
			"min_int": int(sd.get("min_int", 0)), "speed": int(sd.get("speed", 0)),
			"own_init": bool(sd.get("own_init", role == "familiar")), "no_attack": bool(sd.get("no_attack", role == "familiar")),
			"dismissable": bool(sd.get("dismissable", true))})
		if o.is_empty():
			break
		if conc:
			o.conc_summon = c.id + ":" + sp.id
		if group != "":
			o.summon_group = group
		made.append(o)
	if made.is_empty():
		log_line("  There's no room there.")
		if conc:
			end_concentration(c, true)
		return true
	# Investiture of the Chain Master (TCoE): the familiar flies (or, if it swims, swims) 40 ft, its weapon
	# attacks are magical, and its saving throw DCs are the warlock's spell save DC.
	if role == "familiar" and str(c.get("pact_boon", "")) == "chain" and "investiture_of_the_chain_master" in c.get("invocations", []):
		var wl: Dictionary = caster_entry(c, "warlock")
		for o in made:
			if swim_speed(o) > 0:
				o.swim = maxi(int(o.get("swim", 0)), 40)
			else:
				o.fly = maxi(int(o.get("fly", 0)), 40)
			o.magic_attacks = true
			o.dc_override = int(wl.get("dc", 0))
	_durable_summons(c, sp, made)
	enter_initiative(c, made)
	if group != "":
		add_effect(c, {"name": "%s (%s)" % [sp.name, made[0].name] if made.size() == 1 and str(made[0].name) != str(sp.name) else str(sp.name),
			"tag": "summon_timer", "src": c.id, "spell": sp.id, "summon_group": group, "rounds": rounds, "tick_cid": c.id, "tick_on": "start"})
	elif conc:
		add_effect(c, {"name": sp.name, "tag": "summon_conc", "src": c.id, "spell": sp.id, "conc": true, "rounds": maxi(1, rounds), "tick_cid": c.id})
	fx("burst", made[0].pos, made[0].pos, "#c8a0ff", [], "buff")
	match role:
		"familiar":
			log_line("  %s answers the call: %s's familiar. It can't attack, but it can scout, Help, and deliver touch spells." % [nm(made[0]), nm(c)])
		"steed":
			log_line("  %s appears and bows its head to %s." % [nm(made[0]), nm(c)])
		"phantom":
			log_line("  A quasi-real horse takes shape, saddled and bridled (speed %d ft). Any damage ends the spell." % int(made[0].speed))
		_:
			log_line("  %s appear%s." % [", ".join(made.map(func(o): return nm(o))), "s" if made.size() == 1 else ""])
	return true

## A summoned creature leaves: its spell ran out, its caster's concentration ended, it was dismissed, or (a
## Phantom Steed) it took damage. "When the spell ends, the steed gradually fades, giving the rider 1 minute to
## dismount": in a fight a ridden Phantom Steed carries on for ten more rounds; otherwise the rider is set down.
func _summon_expires(o: Dictionary) -> void:
	if o.dead:
		return
	var r: Dictionary = rider_of(o) if o.has("rider") else {}
	if o.get("phantom", false) and not o.get("fading", false):
		_drop_summon_marker(o)
		if not r.is_empty() and s.in_combat:
			o.fading = true
			var g2: String = new_id("g")
			o.summon_group = g2
			add_effect(o, {"name": "Fading", "tag": "fading", "src": o.id, "summon_group": g2, "rounds": 10, "tick_cid": r.id, "tick_on": "end"})
			log_line("  [color=#c8a0ff]%s begins to fade: %s has 1 minute to dismount.[/color]" % [nm(o), nm(r)])
			return
	_vanish(o, "  [color=#c8a0ff]%s fades away.[/color]" % nm(o))

## The caster's "this spell is running" marker goes when the last creature of its casting does.
func _drop_summon_marker(o: Dictionary) -> void:
	var g: String = str(o.get("summon_group", ""))
	var src: Dictionary = C(str(o.get("summoner", "")))
	if g == "" or src.is_empty():
		return
	if all_combatants().any(func(x): return x.id != o.id and not x.dead and str(x.get("summon_group", "")) == g):
		return
	remove_effects_where(src, func(e): return str(e.get("summon_group", "")) == g)

## `o` is gone from the world, leaving nothing behind. Anyone riding it is set down beside it.
func _vanish(o: Dictionary, line: String) -> void:
	if o.dead and o.get("gone", false):
		return
	var r: Dictionary = rider_of(o) if o.has("rider") else {}
	if not r.is_empty():
		_unseat(r, o, _landing(o, r))
		log_line("  %s is set down as %s disappears." % [nm(r), nm(o)])
	_drop_summon_marker(o)
	drop_held_stones(o)
	o.dead = true
	o.gone = true
	if line != "":
		log_line(line)

## Timed summons end with the marker effect of their casting. Rests and the end of a fight clear effects
## without running them down turn by turn, so this catches the ones whose marker has gone.
func _sweep_summons() -> void:
	_tick_conjured()
	_check_thralls()
	for o in all_combatants():
		var g: String = str(o.get("summon_group", ""))
		if g == "" or o.dead:
			continue
		var src: Dictionary = C(str(o.get("summoner", "")))
		if src.is_empty() and not o.get("fading", false):
			continue   # its caster is away: the spell is kept as it was until they are back together
		var held: bool = o.effects.any(func(e): return str(e.get("summon_group", "")) == g) \
			or (not src.is_empty() and src.effects.any(func(e): return str(e.get("summon_group", "")) == g))
		if not held:
			_end_summon_group(g)

## Take creatures that have vanished (a familiar at 0 hit points, a dismissed steed) off the map. In a fight
## the one whose turn it is stays until the turn passes (_advance), unless `all`.
func purge_gone(all := false) -> void:
	for o in all_combatants():
		if not o.get("gone", false):
			continue
		if s.in_combat and not all and is_turn_of(o):
			continue
		var r: Dictionary = rider_of(o) if o.has("rider") else {}
		if not r.is_empty():
			_unseat(r, o, _landing(o, r))
		_order_remove(str(o.id))
		s.combatants.erase(o.id)

## Engine housekeeping the session runs before each broadcast: riders stay on their mounts' cells, links to a
## creature that has left the map are dropped, vanished summons are taken away.
func settle_mounts() -> void:
	for c in all_combatants():
		if c.has("mount"):
			var m: Dictionary = mount_of(c)
			if m.is_empty():
				var old: Dictionary = s.combatants.get(str(c.mount), {})
				c.erase("mount")
				if not old.is_empty() and str(old.get("rider", "")) == str(c.id):
					old.erase("rider")
			else:
				c.pos = m.pos
		if c.has("rider") and rider_of(c).is_empty():
			c.erase("rider")
			_rejoin_order(c, "")
		# A controlled mount left with a turn of its own (a fight saved before v0.25.18) gives it up.
		elif s.in_combat and c.id in s.order and is_controlled_mount(c) and not is_turn_of(c) and str(c.rider) in s.order:
			_order_remove(str(c.id))
	_sweep_summons()
	purge_gone()



# ---------------------------------------------------------------- legendary actions and monster reactions
# A monster's stat block "legendary_actions": [{name, cost (1-3), kind, action, desc}] and "legendary_count" (3
# by default). kind "use": the monster attack or save ability called `action`; "move": up to half its speed
# without provoking opportunity attacks; "special": the DM narrates it. Points (c.legendary.left) come back at
# the start of its turn and are spent during other creatures' turns: the DM picks them from its actions, and a
# monster the game plays (auto monsters) uses one at the end of each other creature's turn when it has a use.
# Monster "reactions": "parry" (EngineBase.parry_bonus), "retaliate" (when a creature within reach hits it with
# a melee attack, it makes attack `action` back), anything else is text for the DM.

## The attack or save ability named `nm` in `c`'s stat block, as an action ({} if none).
func monster_named(c: Dictionary, nm_: String) -> Dictionary:
	for atk in c.get("attacks", []):
		if str(atk.get("name", "")) == nm_:
			return _act("atk:" + str(atk.id), str(atk.name), "weapon", "free", "enemy", int(atk.reach) if atk.melee else int(atk.get("long_range", atk.range)),
				_weapon_desc(atk), {"atk": atk, "cat": "attack"})
	for m in c.get("mactions", []):
		if str(m.get("name", "")) == nm_ and str(m.get("kind", "")) == "save":
			return _monster_action(c, m, "free")
	return {}

func _legendary_actions(c: Dictionary) -> Array:
	var out: Array = []
	if not c.get("legendary_acts", null) is Array or not s.in_combat:
		return out
	var left: int = int(c.get("legendary", {}).get("left", 0))
	for la in c.legendary_acts:
		var cost: int = int(la.get("cost", 1))
		var label := "%s (legendary%s)" % [str(la.get("name", "Legendary action")), "" if cost == 1 else ", %d actions" % cost]
		var a: Dictionary
		match str(la.get("kind", "special")):
			"use":
				var base := monster_named(c, str(la.get("action", "")))
				if base.is_empty():
					continue
				a = base.duplicate(true)
				a.id = "leg:" + str(la.id)
				a.name = label
			"move":
				a = _act("leg:" + str(la.id), label, "legendary", "legendary", "point", maxi(5, int(eff_speed(c) / 2.0) / 5 * 5),
					"Moves up to half its speed without provoking opportunity attacks.", {"cat": "basic"})
			_:
				a = _act("leg:" + str(la.id), label, "legendary", "legendary", "self", 0, str(la.get("desc", "")), {"cat": "feature"})
		a.kind = "legendary"
		a.cost = "legendary"
		a.leg = la
		if is_turn_of(c):
			a.enabled = false
			a.reason = "Legendary actions are taken at the end of other creatures' turns"
		elif left < cost:
			a.enabled = false
			a.reason = "No legendary actions left (%d / %d)" % [left, int(c.legendary.max)]
		out.append(a)
	return out

func _legendary(c: Dictionary, a: Dictionary, targets: Array, cellp: Vector2i) -> bool:
	var la: Dictionary = a.get("leg", {})
	var cost: int = int(la.get("cost", 1))
	if is_turn_of(c) or int(c.get("legendary", {}).get("left", 0)) < cost or is_incapacitated(c) or int(c.hp) <= 0:
		return false
	match str(la.get("kind", "special")):
		"use":
			if a.has("atk"):
				if targets.is_empty():
					return false
				c.legendary.left = int(c.legendary.left) - cost
				log_line("%s takes a legendary action: %s." % [nm(c), str(la.get("name", ""))])
				_attack_with(c, targets[0], a.atk, {})
			else:
				c.legendary.left = int(c.legendary.left) - cost
				log_line("%s takes a legendary action." % nm(c))
				_monster_save_action(c, a, targets, cellp)
		"move":
			var reach: Dictionary = reachable(c, int(a.range))
			if not reach.has(cellp) or reach[cellp].get("occupied", false):
				log_line("[color=#888]%s can't move there with a legendary action.[/color]" % c.name)
				return false
			c.legendary.left = int(c.legendary.left) - cost
			log_line("%s takes a legendary action: %s." % [nm(c), str(la.get("name", "Move"))])
			add_effect(c, {"name": "Legendary move", "tag": "legendary_move", "src": c.id, "mods": {"no_provoke": true}, "rounds": 1, "tick_cid": c.id})
			move(c, cellp, true)
			remove_effects_where(c, func(x): return x.get("tag", "") == "legendary_move")
		_:
			c.legendary.left = int(c.legendary.left) - cost
			log_line("[color=#ffd166]%s takes a legendary action: %s.[/color] %s" % [nm(c), str(la.get("name", "")), str(la.get("desc", ""))])
	return true

## The end of `ended`'s turn: monsters the game plays may spend a legendary action (one each).
func _legendary_window(ended: Dictionary) -> void:
	if not s.in_combat or not s.get("legendary_auto", true):
		return
	for id in s.order.duplicate():
		var m := C(str(id))
		if m.is_empty() or m.id == ended.get("id", "") or not m.get("legendary_acts", null) is Array or int(m.get("legendary", {}).get("left", 0)) <= 0:
			continue
		if int(m.get("owner", 1)) != 1 or str(m.get("team", "")) == "party" or m.get("kind", "") == "pc":
			continue
		if not alive(m) or int(m.hp) <= 0 or is_incapacitated(m):
			continue
		_legendary_ai(m)

## Pick and use one legendary action for a monster the game plays: the costliest attack or save ability that
## has a target, else a move toward the nearest enemy when none is in reach.
func _legendary_ai(m: Dictionary) -> void:
	var acts: Array = _legendary_actions(m).filter(func(a): return a.enabled)
	acts.sort_custom(func(x, y): return int(x.leg.cost) > int(y.leg.cost))
	var foes: Array = all_combatants().filter(func(o): return alive(o) and int(o.hp) > 0 and hostile(m, o) and can_see(m, o))
	if foes.is_empty():
		return
	foes.sort_custom(func(x, y): return dist(m, x) < dist(m, y))
	for a in acts:
		if a.has("atk"):
			var rng: int = int(a.atk.reach) if a.atk.melee else int(a.atk.get("range", 0))
			var inr: Array = foes.filter(func(o): return dist(m, o) <= rng and los(m, o))
			if not inr.is_empty():
				inr.sort_custom(func(x, y): return int(x.hp) < int(y.hp))
				_legendary(m, a, [inr[0]], inr[0].pos)
				return
		elif str(a.leg.get("kind", "")) == "use":
			var t: Dictionary = foes[0]
			var area: Dictionary = a.get("area", {})
			var ok: bool = (not area.is_empty() and str(area.get("shape", "")) == "emanation" and dist(m, t) <= int(area.get("size", 10))) \
				or (dist(m, t) <= maxi(5, int(a.get("range", 30))) and los(m, t))
			if ok:
				_legendary(m, a, [t], t.pos)
				return
	for a in acts:
		if str(a.leg.get("kind", "")) == "move" and not best_melee(m).is_empty() and dist(m, foes[0]) > int(best_melee(m).get("reach", 5)):
			var reach: Dictionary = reachable(m, int(a.range))
			var best := Vector2i(-1, -1)
			var bd := 1 << 30
			for q in reach:
				if reach[q].get("occupied", false):
					continue
				var dd: int = cheb(q, foes[0].pos)
				if dd < bd:
					bd = dd
					best = q
			if best.x >= 0 and best != m.pos:
				_legendary(m, a, [], best)
			return

## A monster's "retaliate" reaction: hit in melee by a creature within its reach, it strikes back.
func _monster_retaliate(t: Dictionary, attacker: Dictionary) -> void:
	if not can_react(t) or int(t.get("hp", 0)) <= 0 or not alive(attacker) or int(attacker.hp) <= 0:
		return
	for r in t.get("reactions_desc", []):
		if not r is Dictionary or str(r.get("kind", "")) != "retaliate":
			continue
		var a := monster_named(t, str(r.get("action", "")))
		if a.is_empty() or not a.has("atk") or dist(t, attacker) > int(a.atk.get("reach", 5)):
			continue
		use_reaction(t)
		log_line("%s strikes back (%s)!" % [nm(t), str(r.get("name", "reaction"))])
		_attack_with(t, attacker, a.atk, {"opportunity": true})
		return
# ---------------------------------------------------------------- pact boons (warlock 3rd)
# c.pact_boon: "blade" (Rules.build_weapon_attacks makes the pact weapon), "chain" (Find Familiar with extra forms,
# and the familiar attacks in the warlock's place), "tome" (Book of Shadows: Rules makes its casting entry) or
# "talisman" (the amulet: c.talisman_on is who wears it, the warlock itself until given away).

## The Pact of the Chain familiar of `c` that is on the map and can act ({} if none).
func chain_familiar(c: Dictionary) -> Dictionary:
	if str(c.get("pact_boon", "")) != "chain":
		return {}
	for o in companions_of(c, "familiar"):
		if alive(o) and int(o.hp) > 0 and not is_incapacitated(o):
			return o
	return {}

## The familiar's own attack from its stat block (it can't attack on its own; the warlock's pact lets it).
func familiar_strike(f: Dictionary) -> Dictionary:
	var m: Dictionary = Data.monster(str(f.get("monster_id", "")))
	for x in m.get("actions", []):
		if str(x.get("kind", "")) in ["melee", "ranged"]:
			var atk := {"id": "fam_" + str(x.get("name", "strike")).to_snake_case(), "name": str(x.name), "melee": str(x.kind) == "melee",
				"to_hit": int(x.get("to_hit", 0)), "damage": x.get("damage", []), "reach": int(x.get("reach", 5)), "range": int(x.get("range", 0)),
				"long_range": int(x.get("long_range", 0)), "on_hit": x.get("on_hit", {}), "props": [], "monster": true,
				"magic": bool(f.get("magic_attacks", false))}
			# Investiture of the Chain Master: the familiar's saving throw DCs are its warlock's spell save DC.
			if int(f.get("dc_override", 0)) > 0 and atk.on_hit is Dictionary and atk.on_hit.has("dc"):
				atk.on_hit = atk.on_hit.duplicate(true)
				atk.on_hit.dc = int(f.dc_override)
			return atk
	return {}

## Whoever wears `w`'s Pact of the Talisman amulet ({} if nobody can use it now).
func talisman_wearer(w: Dictionary) -> Dictionary:
	if str(w.get("pact_boon", "")) != "talisman":
		return {}
	var t := C(str(w.get("talisman_on", w.get("id", ""))))
	return t if not t.is_empty() and alive(t) else {}

## Rebuke of the Talisman: when the talisman's wearer is hit by an attacker within 30 ft of the warlock, the
## warlock's reaction deals psychic damage equal to its proficiency bonus and pushes the attacker 10 ft away.
func _rebuke_of_the_talisman(attacker: Dictionary, t: Dictionary) -> void:
	var w: Dictionary = talisman_of(t)
	if w.is_empty() or not "rebuke_of_the_talisman" in w.get("invocations", []) or not can_react(w) or w.hp <= 0:
		return
	if not alive(attacker) or attacker.hp <= 0 or dist(w, attacker) > 30 or not can_see(w, attacker):
		return
	use_reaction(w)
	log_line("%s's talisman rebukes %s!" % [nm(w), nm(attacker)])
	apply_damage(attacker, [{"amount": int(w.prof), "type": "psychic"}], w, {"magic": true})
	if alive(attacker) and attacker.hp > 0:
		push_creature(attacker, center_of(t), 10)

## Gift of the Ever-Living Ones: healing dice roll their maximum for `t` while its Pact of the Chain familiar is
## within 100 ft.
func ever_living_gift(t: Dictionary) -> bool:
	if not "gift_of_the_ever_living_ones" in t.get("invocations", []):
		return false
	var f := chain_familiar(t)
	return not f.is_empty() and dist(t, f) <= 100

## Actions the pact boons give: the chain familiar's strike in place of one of your attacks (and, with
## Investiture of the Chain Master, as a bonus action), handing the talisman to an ally, Bond of the Talisman.
func _pact_actions(c: Dictionary) -> Array:
	var out: Array = []
	var f := chain_familiar(c)
	if not f.is_empty():
		var atk := familiar_strike(f)
		if not atk.is_empty():
			var desc := "Forgo one of your attacks: %s uses its reaction to attack (%s, +%d)." % [f.name, atk.name, int(atk.to_hit)]
			var a := _act("chain_strike", "%s attacks" % f.name, "pact", "attack", "enemy", 0, desc, {"cat": "attack", "familiar": str(f.id)})
			if not can_react(f):
				a.enabled = false
				a.reason = "%s has used its reaction" % f.name
			out.append(a)
			if "investiture_of_the_chain_master" in c.get("invocations", []):
				var b := _act("chain_command", "Command %s to attack" % f.name, "pact", "bonus", "enemy", 0,
					"Investiture of the Chain Master: %s uses its reaction to attack (%s)." % [f.name, atk.name], {"cat": "attack", "familiar": str(f.id)})
				if not can_react(f):
					b.enabled = false
					b.reason = "%s has used its reaction" % f.name
				out.append(b)
	if str(c.get("pact_boon", "")) == "talisman":
		var wearer := talisman_wearer(c)
		out.append(_act("give_talisman", "Give the talisman", "pact", "free" if not s.in_combat or not c.get("turn", {}).get("obj_used", false) else "action", "ally", 5,
			"Hand your talisman to a creature within 5 ft (or take it back: pick yourself). Now worn by %s." % (wearer.name if not wearer.is_empty() else "nobody"), {"cat": "feature"}))
		if "bond_of_the_talisman" in c.get("invocations", []) and not wearer.is_empty() and wearer.id != c.id:
			var bt := _act("bond_talisman", "Bond of the Talisman", "pact", "action", "self", 0,
				"Teleport to an unoccupied space within 5 ft of %s, who wears your talisman." % wearer.name, {"cat": "feature", "res": "bond_of_the_talisman"})
			if res_left(c, "bond_of_the_talisman") <= 0:
				bt.enabled = false
				bt.reason = "No uses left (they come back after a long rest)"
			out.append(bt)
	return out

func _pact_action(c: Dictionary, a: Dictionary, targets: Array) -> bool:
	match str(a.id):
		"chain_strike", "chain_command":
			var f := C(str(a.get("familiar", "")))
			var t: Dictionary = targets[0] if not targets.is_empty() else {}
			if f.is_empty() or t.is_empty() or not can_react(f):
				return false
			var atk := familiar_strike(f)
			var reach: int = int(atk.reach) if atk.melee else int(atk.get("long_range", atk.range))
			if dist(f, t) > reach:
				log_line("[color=#888]%s is out of %s's reach.[/color]" % [t.name, f.name])
				return false
			pay(c, a.cost)
			use_reaction(f)
			log_line("%s sends %s at %s." % [nm(c), nm(f), nm(t)])
			_attack_with(f, t, atk, {})
		"give_talisman":
			var t: Dictionary = targets[0] if not targets.is_empty() else c
			if t.id != c.id and dist(c, t) > 5:
				return false
			if s.in_combat:
				if str(a.cost) == "free":
					c.turn.obj_used = true
				else:
					pay(c, "action")
			c.talisman_on = str(t.id)
			log_line("%s %s." % [nm(c), "puts the talisman back on" if t.id == c.id else "hands the talisman to " + nm(t)])
		"bond_talisman":
			var w := talisman_wearer(c)
			if w.is_empty() or res_left(c, "bond_of_the_talisman") <= 0:
				return false
			var spot: Vector2i = _free_spot_near(w.pos, int(c.sz))
			if spot.x < 0 or cheb(spot, w.pos) > 1 + int(w.sz) - 1:
				log_line("[color=#888]There's no room beside %s.[/color]" % w.name)
				return false
			pay(c, "action")
			spend_res(c, "bond_of_the_talisman")
			teleport(c, spot)
			log_line("%s steps through the talisman's bond to %s's side." % [nm(c), nm(w)])
		_:
			return false
	return true
# ---------------------------------------------------------------- Beast Master
# Ranger's Companion (PHB p.93, with its errata). The beast (CombatantFactory.ranger_companion, flag
# beast_companion) joins its ranger in every fight and acts right after it. On the ranger's turn the ranger may
# command it to Attack with its action (with Extra Attack the command takes one of the Attack action's attacks
# instead), or to Dash, Disengage or Help (a bonus action with Exceptional Training). Without a command the
# beast can move and Dodge, nothing more. A ranger who is down, incapacitated or away leaves it to act on its
# own. A companion that dies is replaced after the ranger's next long rest (c.companion_lost).
# Command: o.cmd ("attack" | "other") with o.cmd_round, the round it was given.

## The ranger's beast companion on the map ({} if none).
func beast_companion_of(c: Dictionary) -> Dictionary:
	for o in companions_of(c, "beast_companion"):
		if alive(o):
			return o
	return {}

## Bring in the companion of Beast Master ranger `c` if it has none about (at the start of a fight, or called
## outside one). Returns the companion, or {} (not a Beast Master, the last one died and no long rest since, or
## no room).
func ensure_beast_companion(c: Dictionary) -> Dictionary:
	if not c.get("features", {}).has("rangers_companion") or not alive(c) or int(c.hp) <= 0 or c.get("companion_lost", false):
		return {}
	var have := beast_companion_of(c)
	if not have.is_empty():
		return have
	var chs = c.get("choices", {})
	var mid: String = str(chs.get("ranger_beast", "wolf")) if chs is Dictionary else "wolf"
	var o: Dictionary = CombatantFactory.ranger_companion(new_id("s"), c, mid)
	var spot: Vector2i = _free_spot_near(c.pos, int(o.sz), water_only(o))
	if spot.x < 0:
		return {}
	o.pos = spot
	o.name = "%s's %s" % [str(c.name).get_slice(" ", 0), str(o.name)]
	var taken := {}
	for x in all_combatants():
		taken[str(x.name)] = true
	if taken.has(o.name):
		var n := 2
		while taken.has("%s %d" % [o.name, n]):
			n += 1
		o.name = "%s %d" % [o.name, n]
	s.combatants[o.id] = o
	log_line("%s pads up beside %s." % [nm(o), nm(c)])
	return o

## What beast companion `o` may do right now: "any" (outside a fight, or its ranger can't give orders),
## "attack" or "other" (the command it was given this round), or "" (no command: move and Dodge only).
func beast_commanded(o: Dictionary) -> String:
	if not s.in_combat:
		return "any"
	var r: Dictionary = C(str(o.get("summoner", "")))
	if r.is_empty() or not alive(r) or int(r.hp) <= 0 or is_incapacitated(r):
		return "any"
	if int(o.get("cmd_round", -1)) != int(s.round):
		return ""
	return str(o.get("cmd", ""))

## Switch off what an uncommanded companion can't do (see beast_commanded).
func _gate_beast_companion(c: Dictionary, out: Array) -> void:
	if not c.get("beast_companion", false):
		return
	var cmd := beast_commanded(c)
	if cmd == "any":
		return
	var boss: String = str(C(str(c.get("summoner", ""))).get("name", "your ranger"))
	for a in out:
		if not a.enabled:
			continue
		var attackish: bool = str(a.get("cat", "")) == "attack" or a.id in ["grapple", "shove_prone", "shove_push"]
		if attackish and cmd != "attack":
			a.enabled = false
			a.reason = "Waits for %s to command an attack" % boss
		elif a.id in ["dash", "disengage", "help", "help_check", "hide", "hide_careful"] and cmd == "":
			a.enabled = false
			a.reason = "Waits for %s's command (it can still move and Dodge)" % boss

## The ranger's commands (and, outside a fight, calling a companion that isn't on the map).
func _beast_master_actions(c: Dictionary) -> Array:
	var out: Array = []
	if not c.features.has("rangers_companion"):
		return out
	var o := beast_companion_of(c)
	if o.is_empty():
		if not s.in_combat and not c.get("companion_lost", false):
			var chs = c.get("choices", {})
			var mid: String = str(chs.get("ranger_beast", "wolf")) if chs is Dictionary else "wolf"
			out.append(_act("beast_call", "Call Companion (%s)" % str(Data.monster(mid).get("name", mid)), "feature", "free", "self", 0,
				"Your animal companion comes to your side.", {"cat": "feature"}))
		return out
	if not s.in_combat:
		return out
	var cmd: String = str(o.get("cmd", "")) if int(o.get("cmd_round", -1)) == int(s.round) else ""
	var cant: String = "%s can't act" % o.name if int(o.hp) <= 0 or is_incapacitated(o) else ""
	var fury: String = " twice" if int(o.get("vals", {}).get("attacks", 1)) >= 2 else ""
	var a1 := _act("beast_cmd_attack", "Command %s: Attack" % o.name, "feature", "attack" if c.features.has("extra_attack") else "action", "self", 0,
		"On its turn (right after yours) %s may attack%s.%s" % [o.name, fury, " This takes one of your attacks." if c.features.has("extra_attack") else " This takes your action."],
		{"cat": "feature", "companion": o.id})
	if cmd == "attack" or cant != "":
		a1.enabled = false
		a1.reason = cant if cant != "" else "Already commanded"
	out.append(a1)
	var trained: bool = c.features.has("exceptional_training")
	var a2 := _act("beast_cmd_other", "Command %s: Dash, Disengage or Help" % o.name, "feature", "bonus" if trained else "action", "self", 0,
		"On its turn %s may Dash, Disengage or Help (it can always move and Dodge)." % o.name, {"cat": "feature", "companion": o.id})
	if cmd != "" or cant != "":
		a2.enabled = false
		a2.reason = cant if cant != "" else "Already commanded"
	out.append(a2)
	return out

func _beast_command(c: Dictionary, a: Dictionary) -> void:
	if a.id == "beast_call":
		ensure_beast_companion(c)
		return
	var o: Dictionary = C(str(a.get("companion", "")))
	if o.is_empty() or not alive(o):
		return
	o.cmd = "attack" if a.id == "beast_cmd_attack" else "other"
	o.cmd_round = int(s.round)
	log_line("%s commands %s to %s." % [nm(c), nm(o), "attack" if o.cmd == "attack" else "move in (Dash, Disengage or Help)"])

## Favored Foe (TCoE ranger 1st): `c` hits `t` with an attack roll. A creature already marked by `c` takes the
## extra die the first time on each of the ranger's turns; an unmarked one can be marked (a use, and the ranger's
## concentration) and takes the die at once. The game asks a player first; an automatic ranger marks only when
## it isn't concentrating on anything. Returns the dice to add, or "".
func favored_foe_hit(c: Dictionary, t: Dictionary, my_turn: bool, once: Dictionary) -> String:
	if not c.get("features", {}).has("favored_foe") or not alive(t) or t.id == c.id:
		return ""
	var rl: int = int(c.get("class_levels", {}).get("ranger", 1))
	var die: String = "1d4" if rl < 6 else ("1d6" if rl < 14 else "1d8")
	var marked: bool = t.effects.any(func(e): return e.get("tag", "") == "favored_foe" and e.get("src", "") == c.id)
	if not marked:
		if res_left(c, "favored_foe") <= 0 or not hostile(c, t):
			return ""
		var already: bool = c.conc.get("spell", "") == "favored_foe"
		var detail: String = "You hit %s. Mark it as your favored enemy for 1 minute (concentration%s)? The first hit on it each of your turns deals %s extra damage. %d use%s left." % [t.name,
			", ending %s" % str(c.conc.get("name", "your spell")) if not c.conc.is_empty() else "", die, res_left(c, "favored_foe"), "" if res_left(c, "favored_foe") == 1 else "s"]
		if already or not fix_use(c, "favored_foe", c.conc.is_empty(), detail):
			return ""
		spend_res(c, "favored_foe")
		start_concentration(c, "favored_foe", "Favored Foe")
		add_effect(t, {"name": "Favored Foe", "tag": "favored_foe", "src": c.id, "spell": "favored_foe", "conc": true, "rounds": 10, "tick_cid": c.id})
		log_line("  %s marks %s as a favored foe." % [nm(c), nm(t)])
	if not my_turn or once.get("favored_foe", false):
		return ""
	once.favored_foe = true
	return die

## Primeval Awareness (ranger 3rd): a ranger spell slot to sense which of seven creature types are about.
const PRIMEVAL_TYPES := ["aberration", "celestial", "dragon", "elemental", "fey", "fiend", "undead"]
func _primeval_awareness(c: Dictionary) -> void:
	var lv: int = lowest_slot(c, 1)
	if lv <= 0 or not spend_slot(c, lv):
		log_line("[color=#888]%s has no spell slot to spend.[/color]" % c.name)
		return
	var found: Array = []
	for o in all_combatants():
		if o.id == c.id or o.get("dead", false) or not alive(o):
			continue
		var ty: String = str(o.get("type", "")).to_lower()
		for k in PRIMEVAL_TYPES:
			if ty.begins_with(k) and not k in found:
				found.append(k)
	found.sort()
	if found.is_empty():
		log_line("%s reaches out with primeval senses (level %d slot): no aberrations, celestials, dragons, elementals, fey, fiends or undead are near." % [nm(c), lv])
	else:
		log_line("%s reaches out with primeval senses (level %d slot): [b]%s[/b] %s near." % [nm(c), lv, ", ".join(found.map(func(k): return {"fey": "fey", "undead": "undead"}.get(k, k + "s"))), "is" if found.size() == 1 and found[0] in ["fey", "undead"] else "are"])

# ---------------------------------------------------------------- familiars & dismissal

## Actions a summoner has for its creatures: dismiss one (an action), call a dismissed familiar back.
func _companion_actions(c: Dictionary) -> Array:
	var out: Array = []
	for o in companions_of(c):
		if not o.get("dismissable", false) or o.get("fading", false):
			continue
		var what: String = "It leaves."
		if o.get("familiar", false):
			what = "It slips into a pocket dimension and waits there. Recall it with an action: it reappears within 30 ft of you."
		elif o.get("steed", false):
			what = "It disappears. Casting the spell again brings the same steed back, whole."
		elif o.get("phantom", false):
			what = "The spell ends and the steed fades away (in a fight, a rider gets a minute to climb down first)."
		out.append(_act("dismiss:" + str(o.id), "Dismiss " + str(o.name), "companion", "action", "self", 0, what, {"cat": "feature", "companion": str(o.id)}))
	var pf = c.get("pocket_familiar", null)
	if pf is Dictionary and not pf.is_empty():
		out.append(_act("recall_familiar", "Recall " + str(pf.get("name", "Familiar")), "companion", "action", "point", 30,
			"Your familiar reappears in an unoccupied space within 30 ft of you, as it was when you dismissed it.", {"cat": "feature"}))
	return out

func _companion_action(c: Dictionary, a: Dictionary, cellp: Vector2i) -> bool:
	if a.id == "recall_familiar":
		var pf = c.get("pocket_familiar", null)
		if not pf is Dictionary or pf.is_empty():
			return false
		var f: Dictionary = pf.duplicate(true)
		var spot: Vector2i = _free_spot_near(cellp, int(f.get("sz", 1)), water_only(f))
		if spot.x < 0 or cheb(spot, c.pos) * 5 > 30:
			log_line("[color=#888]There's no room for %s there.[/color]" % str(f.get("name", "the familiar")))
			return false
		pay(c, a.cost)
		if s.combatants.has(f.id):
			f.id = new_id("s")
		f.pos = spot
		f.summoner = c.id
		f.owner = c.owner
		f.team = c.team
		f.ai = c.get("ai", false)
		f.dead = false
		f.erase("gone")
		f.erase("orphan")
		f.turn = {}
		c.erase("pocket_familiar")
		s.combatants[f.id] = f
		enter_initiative(c, [f])
		fx("burst", spot, spot, "#c8a0ff", [], "buff")
		log_line("%s calls %s back from its pocket dimension." % [nm(c), nm(f)])
		return true
	var o: Dictionary = C(str(a.get("companion", "")))
	if o.is_empty() or str(o.get("summoner", "")) != str(c.id) or o.dead:
		return false
	pay(c, a.cost)
	if o.get("familiar", false):
		# Its record waits with the caster, exactly as it is (hit points included).
		var keep: Dictionary = o.duplicate(true)
		keep.turn = {}
		keep.effects = []
		keep.erase("mount")
		keep.erase("rider")
		_vanish(o, "%s sends %s to its pocket dimension." % [nm(c), nm(o)])
		keep.dead = false
		keep.erase("gone")
		c.pocket_familiar = keep
	elif o.get("phantom", false):
		log_line("%s lets the Phantom Steed go." % nm(c))
		_summon_expires(o)
	else:
		_vanish(o, "%s dismisses %s." % [nm(c), nm(o)])
	return true

## Find Familiar: "when you cast a spell with a range of touch, your familiar can deliver the spell as if it
## had cast the spell. Your familiar must be within 100 feet of you, and it must use its reaction." The
## familiar of `c` that can carry touch spell `a` to `t` ({} if none can).
func touch_courier(c: Dictionary, a: Dictionary, t: Dictionary) -> Dictionary:
	if str(a.get("kind", "")) != "spell" or t.is_empty() or not str(a.get("target", "")) in ["enemy", "ally", "creature", "ally_other", "ally_dead"]:
		return {}
	var sp: Dictionary = Data.spell(str(a.get("spell", "")))
	var cb = sp.get("combat", null)
	# Touch = a range of 5 ft. The blade cantrips are weapon swings, not touches.
	if int(sp.get("range", 0)) != 5 or not cb is Dictionary or cb.get("weapon_attack", false) or str(cb.get("special", "")) in ["booming_blade", "green_flame_blade"]:
		return {}
	for o in all_combatants():
		if not o.get("familiar", false) or str(o.get("summoner", "")) != str(c.id) or not alive(o) or o.hp <= 0 or is_incapacitated(o):
			continue
		if not can_react(o) or not same_space(c, o) or dist(c, o) > 100 or dist(o, t) > 5:
			continue
		if o.id == t.id or los(o, t):
			return o
	return {}

# ---------------------------------------------------------------- riding

func is_controlled_mount(m: Dictionary) -> bool:
	return m.has("rider") and not rider_of(m).is_empty() and str(m.get("mount_mode", "controlled")) == "controlled"

## The mount `c` is steering ({} if it isn't riding one it directs). Outside a fight there are no turns to
## take, so a rider steers any mount.
func steers(c: Dictionary) -> Dictionary:
	var m: Dictionary = mount_of(c)
	if m.is_empty():
		return {}
	if not s.in_combat or str(m.get("mount_mode", "controlled")) == "controlled":
		return m
	return {}

func _carry_rider(m: Dictionary) -> void:
	if not m.has("rider"):
		return
	var r: Dictionary = rider_of(m)
	if not r.is_empty():
		r.pos = m.pos

## Creatures `c` could climb onto now: its own side (a willing creature), within 5 ft, at least one size
## larger, up and able, and neither ridden nor riding.
func mount_candidates(c: Dictionary) -> Array:
	var out: Array = []
	if c.is_empty() or (c.has("mount") and not mount_of(c).is_empty()) or (c.has("rider") and not rider_of(c).is_empty()) or in_rope(c):
		return out
	for o in all_combatants():
		if o.id == c.id or not alive(o) or o.hp <= 0 or hostile(c, o) or hostile(o, c) or is_incapacitated(o):
			continue
		# Not something to sit on: a cannon, an animated object, a servant; nor a party member in their own shape.
		if str(o.get("cannon", "")) != "" or o.get("servant", false) or o.has("animated") or (o.kind == "pc" and o.form.is_empty()):
			continue
		if (o.has("rider") and not rider_of(o).is_empty()) or (o.has("mount") and not mount_of(o).is_empty()) or in_rope(o) or not same_space(c, o):
			continue
		if size_rank(o) < size_rank(c) + 1 or dist(c, o) > 5:
			continue
		out.append(o)
	return out

## Half the rider's speed: what it costs to mount or dismount.
func mount_cost(c: Dictionary) -> int:
	# Born to the Saddle (Cavalier 3rd): only 5 ft of movement.
	if c.get("features", {}).has("born_to_the_saddle"):
		return mini(5, stand_cost(c))
	return stand_cost(c)

## Why `c` can't mount or dismount right now ("" if it can).
func mount_block_reason(c: Dictionary) -> String:
	if not s.in_combat:
		return ""
	if not is_turn_of(c):
		return "Not your turn"
	if c.get("turn", {}).get("mounted", false):
		return "You can mount or dismount once on your turn"
	if own_move_left(c) < mount_cost(c) or eff_speed(c) <= 0:
		return "Not enough movement (needs %d ft of your own)" % mount_cost(c) if eff_speed(c) > 0 else "Your speed is 0"
	return ""

func _mount_actions(c: Dictionary) -> Array:
	var out: Array = []
	var m: Dictionary = mount_of(c) if c.has("mount") else {}
	if m.is_empty():
		for o in mount_candidates(c):
			var a = _act("mount:" + str(o.id), "Mount " + str(o.name), "basic", "free", "self", 0,
				"Climb onto %s. Costs half your speed (%d ft), once on your turn. It then carries you: moving moves the mount, at its speed (%d ft), and it can Dash, Disengage or Dodge." % [str(o.name), mount_cost(c), eff_speed(o)],
				{"cat": "basic", "base": "mount", "mount_id": str(o.id)})
			var why: String = "Stand up first" if has_cond(c, "prone") else mount_block_reason(c)
			if why != "":
				a.enabled = false
				a.reason = why
			out.append(a)
		return out
	var controlled: bool = str(m.get("mount_mode", "controlled")) == "controlled"
	var da = _act("dismount", "Dismount", "basic", "free", "point", 5,
		"Get down from %s into a free space within 5 ft of it (click where). Costs half your speed (%d ft), once on your turn." % [str(m.name), mount_cost(c)], {"cat": "basic"})
	var dwhy: String = mount_block_reason(c)
	if dwhy == "" and _landing(m, c).x < 0:
		dwhy = "No free space beside the mount"
	if dwhy != "":
		da.enabled = false
		da.reason = dwhy
	out.append(da)
	# A controlled mount's action: Dash, Disengage or Dodge, on the rider's turn.
	if controlled and s.in_combat:
		var spent: bool = int(m.get("turn", {}).get("action", 0)) <= 0
		for row in [["mount_dash", "Dash", "It gains extra movement equal to its speed (%d ft) this turn." % eff_speed(m)],
				["mount_disengage", "Disengage", "Its movement doesn't provoke opportunity attacks this turn."],
				["mount_dodge", "Dodge", "Attacks against the mount have disadvantage and it has advantage on DEX saves until your next turn."]]:
			var ma = _act(str(row[0]), "%s: %s" % [str(m.name), str(row[1])], "basic", "free", "self", 0,
				"Your mount's action (a controlled mount can only Dash, Disengage or Dodge). " + str(row[2]), {"cat": "basic", "base": str(row[0])})
			if spent and is_turn_of(c):
				ma.enabled = false
				ma.reason = "%s has used its action" % str(m.name)
			out.append(ma)
	# An intelligent mount can be left to act for itself (the DM can allow it for any mount: set_mount_mode).
	if int(m.get("scores", {}).get("int", 0)) >= INDEPENDENT_INT or not controlled:
		out.append(_act("tog:mount_mode", "Mount", "toggle", "free", "self", 0,
			"Controlled: %s moves on your turn where you direct it, and can only Dash, Disengage or Dodge. Independent: it takes its own turn and can attack, but goes where it chooses while you are carried. Change it on your turn." % str(m.name),
			{"cat": "toggle", "key": "mount_mode", "on": not controlled, "value_text": "controlled" if controlled else "independent"}))
	return out

## Climb onto `m`. Returns true if `c` is now riding it.
func mount_up(c: Dictionary, m: Dictionary) -> bool:
	if m.is_empty() or not mount_candidates(c).any(func(o): return o.id == m.id):
		log_line("[color=#888]%s can't mount that.[/color]" % c.name)
		return false
	var why: String = "stand up first" if has_cond(c, "prone") else mount_block_reason(c)
	if why != "":
		log_line("[color=#888]%s can't mount %s: %s.[/color]" % [c.name, m.name, why.to_lower()])
		return false
	if s.in_combat:
		c.turn.moved = int(c.turn.get("moved", 0)) + mount_cost(c)
		c.turn.mounted = true
	c.mount = m.id
	m.rider = c.id
	m.mount_mode = "controlled"
	c.pos = m.pos
	events.append({"t": "move", "cid": c.id, "path": [m.pos]})
	log_line("%s mounts %s." % [nm(c), nm(m)])
	if s.in_combat:
		# "The initiative of a controlled mount changes to match yours when you mount it. It moves as you
		# direct it" and can move and act on the turn it is mounted, unless it has had its turn this round.
		_order_remove(str(m.id))
		m.init = int(c.get("init", 0))
		if int(m.get("turn_round", -1)) != int(s.round) or m.get("turn", {}).is_empty():
			m.turn = new_turn(m)
			m.turn.serial = int(s.get("turn_serial", 0))
		m.turn_round = int(s.round)
	sync_move(c)
	return true

## Get down from the mount, into `to` if it is a free space beside it (else the nearest one).
func dismount(c: Dictionary, to = null) -> bool:
	var m: Dictionary = mount_of(c)
	if m.is_empty():
		return false
	var why: String = mount_block_reason(c)
	var spot: Vector2i = _landing(m, c, to)
	if why == "" and spot.x < 0:
		why = "no free space beside the mount"
	if why != "":
		log_line("[color=#888]%s can't dismount: %s.[/color]" % [c.name, why.to_lower()])
		return false
	if s.in_combat:
		c.turn.moved = int(c.turn.get("moved", 0)) + mount_cost(c)
		c.turn.mounted = true
	_unseat(c, m, spot)
	log_line("%s dismounts from %s." % [nm(c), nm(m)])
	return true

## A free space for `c` beside `m`: `want` if it is one, else the nearest to `want` (or any). (-1, -1) if none.
func _landing(m: Dictionary, c: Dictionary, want = null) -> Vector2i:
	var mcells: Array = occupied_cells(m)
	var sz: int = int(c.get("sz", 1))
	var best := Vector2i(-1, -1)
	var best_d: float = 1e9
	var seen := {}
	for q in mcells:
		for dx in range(-sz, 2):
			for dy in range(-sz, 2):
				var p: Vector2i = q + Vector2i(dx, dy)
				if seen.has(p):
					continue
				seen[p] = true
				var ok := true
				var touching := false
				for ox in sz:
					for oy in sz:
						var w: Vector2i = p + Vector2i(ox, oy)
						if w in mcells or not in_bounds(w) or blocks_move(w) or cell(w) == PIT or not creature_at(w, str(c.get("id", ""))).is_empty():
							ok = false
						for mc in mcells:
							if cheb(w, mc) <= 1:
								touching = true
				if not ok or not touching:
					continue
				if want is Vector2i and p == want:
					return p
				var d: float = Vector2(p).distance_to(Vector2(want)) if want is Vector2i else Vector2(p).distance_to(Vector2(c.get("pos", m.pos)))
				if d < best_d:
					best_d = d
					best = p
	return best

## `c` is off `m` and stands at `spot` (anywhere near, if there is no free space beside the mount).
func _unseat(c: Dictionary, m: Dictionary, spot: Vector2i) -> void:
	_leave_saddle(c)
	c.pos = spot if spot.x >= 0 else _free_cell_near(m.pos)
	events.append({"t": "move", "cid": c.id, "path": [c.pos]})
	sync_move(c)

## Break the link between `c` and its mount without moving anyone. The mount takes its own turns again.
func _leave_saddle(c: Dictionary) -> void:
	var m: Dictionary = s.combatants.get(str(c.get("mount", "")), {})
	c.erase("mount")
	if m.is_empty():
		return
	if str(m.get("rider", "")) == str(c.id):
		m.erase("rider")
	_rejoin_order(m, str(c.id))

## A mount that was carried on its rider's turn goes back into the initiative, right after the rider. If it
## has already moved this round (under the rider), its next turn of its own is the round after.
func _rejoin_order(m: Dictionary, rider_id: String) -> void:
	if not s.in_combat or not alive(m) or m.hp <= 0 or m.id in s.order:
		return
	_order_insert_after(str(m.id), rider_id)
	if int(m.get("turn_round", -1)) == int(s.round):
		m.skip_round = int(s.round)

## A rider thrown out of the saddle by a push or pull lands beside the mount, on the side of `toward`. Returns
## true if `t` was riding.
func _thrown_from_saddle(t: Dictionary, toward: Vector2i) -> bool:
	if not t.has("mount"):
		return false
	var m: Dictionary = mount_of(t)
	if m.is_empty():
		return false
	log_line("  %s is torn from the saddle." % nm(t))
	_unseat(t, m, _landing(m, t, toward))
	return true

## "If an effect moves your mount against its will while you're on it, you must succeed on a DC 10 Dexterity
## saving throw or fall off the mount, landing prone in a space within 5 feet of it."
func _mount_jolted(m: Dictionary) -> void:
	if not m.has("rider"):
		return
	var r: Dictionary = rider_of(m)
	if r.is_empty():
		return
	r.pos = m.pos
	log_line("  %s is thrown about in the saddle." % nm(r))
	if Inventory.FN.cavalier(self, m, r):
		return
	if saving_throw(r, "dex", MOUNT_SAVE_DC, {}, {"adv": 1 if r.get("features", {}).has("born_to_the_saddle") or _military_saddle(m) else 0}):
		log_line("  %s stays mounted." % nm(r))
		return
	log_line("  %s falls from %s." % [nm(r), nm(m)])
	_unseat(r, m, _landing(m, r))
	if _lands_on_feet(r):
		return
	add_effect(r, {"name": "Prone", "cond": "prone", "src": m.id, "rounds": 99, "tick_cid": r.id})

## A military saddle (PHB p.157, fitted in an owned animal's packs: Hauling) gives advantage on any check to remain mounted.
func _military_saddle(m: Dictionary) -> bool:
	return not m.is_empty() and m.get("tags", {}) is Dictionary and m.get("tags", {}).has("military_saddle")

## Born to the Saddle (Cavalier 3rd): falling off a mount (no more than 10 ft), the cavalier lands on its feet if
## it isn't incapacitated.
func _lands_on_feet(r: Dictionary) -> bool:
	if not r.get("features", {}).has("born_to_the_saddle") or is_incapacitated(r):
		return false
	log_line("  %s lands on their feet (Born to the Saddle)." % nm(r))
	return true

## Called before the prone condition lands on `t` (EngineBase.add_effect). A rider makes a DC 10 DEX save: on
## a success it keeps its seat and isn't knocked prone (returns false); on a failure it falls off, prone. A
## mount going down takes its rider out of the saddle. Returns whether `t` is knocked prone.
func _mounted_prone(t: Dictionary) -> bool:
	var m: Dictionary = mount_of(t) if t.has("mount") else {}
	if not m.is_empty():
		log_line("  %s is nearly unseated." % nm(t))
		if Inventory.FN.cavalier(self, m, t):
			return false
		if saving_throw(t, "dex", MOUNT_SAVE_DC, {}, {"adv": 1 if t.get("features", {}).has("born_to_the_saddle") or _military_saddle(m) else 0}):
			log_line("  %s keeps their seat." % nm(t))
			return false
		log_line("  %s falls from %s." % [nm(t), nm(m)])
		_unseat(t, m, _landing(m, t))
		return not _lands_on_feet(t)
	var r: Dictionary = rider_of(t) if t.has("rider") else {}
	if not r.is_empty():
		_mount_falls(t, r)
	return true

## "If your mount is knocked prone, you can use your reaction to dismount it as it falls and land on your
## feet. Otherwise, you are dismounted and fall prone in a space within 5 feet of it." The same when it drops.
func _mount_falls(m: Dictionary, r: Dictionary) -> void:
	var clear: bool = can_react(r) and not is_incapacitated(r)
	_unseat(r, m, _landing(m, r))
	if _lands_on_feet(r):
		return
	if clear:
		use_reaction(r)
		log_line("  %s leaps clear as %s goes down (reaction) and lands on their feet." % [nm(r), nm(m)])
	else:
		log_line("  %s is thrown as %s goes down." % [nm(r), nm(m)])
		add_effect(r, {"name": "Prone", "cond": "prone", "src": m.id, "rounds": 99, "tick_cid": r.id})

## `t` has just dropped to 0 hit points (EngineBase.apply_damage). A rider leaves the saddle; a mount takes
## its rider down with it.
func _mount_casualty(t: Dictionary) -> void:
	var m: Dictionary = mount_of(t) if t.has("mount") else {}
	if not m.is_empty():
		_unseat(t, m, _landing(m, t))
		return
	var r: Dictionary = rider_of(t) if t.has("rider") else {}
	if not r.is_empty() and (t.hp <= 0 or not alive(t)):
		_mount_falls(t, r)

## The controlled mount's action on the rider's turn: Dash, Disengage or Dodge.
func _mount_action(c: Dictionary, base: String) -> void:
	var m: Dictionary = mount_of(c)
	if m.is_empty() or not is_controlled_mount(m):
		return
	if s.in_combat:
		if not is_turn_of(c) or int(m.get("turn", {}).get("action", 0)) <= 0:
			log_line("[color=#888]%s has no action left.[/color]" % m.name)
			return
		m.turn.action = 0
	match base:
		"mount_dash":
			if s.in_combat:
				m.turn.dashes = int(m.turn.get("dashes", 0)) + 1
			log_line("%s spurs %s on: it dashes." % [nm(c), nm(m)])
		"mount_disengage":
			if s.in_combat:
				m.turn.disengaged = true
			log_line("%s wheels %s away: it disengages." % [nm(c), nm(m)])
		"mount_dodge":
			add_effect(m, {"name": "Dodging", "tag": "dodge", "src": m.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
			log_line("%s has %s weave and dodge." % [nm(c), nm(m)])
	sync_move(c)

## Make `rider`'s mount controlled or independent. The rider can let an intelligent mount (INT 6 or more) act
## for itself; `forced` (the DM) allows it for any mount. Returns "" when done, else why not.
func set_mount_mode(rider: Dictionary, mode: String, forced := false) -> String:
	var m: Dictionary = mount_of(rider) if rider.has("mount") else {}
	if m.is_empty():
		return "%s isn't riding anything." % str(rider.get("name", "That creature"))
	if not mode in ["controlled", "independent"] or str(m.get("mount_mode", "controlled")) == mode:
		return ""
	if mode == "independent" and not forced and int(m.get("scores", {}).get("int", 0)) < INDEPENDENT_INT:
		return "%s isn't clever enough to act on its own (the DM can allow it)." % str(m.name)
	if s.in_combat:
		if is_turn_of(m):
			return "Finish %s's turn first." % str(m.name)
		if not forced and not is_turn_of(rider):
			return "Change this on %s's turn." % str(rider.name)
	m.mount_mode = mode
	if s.in_combat:
		if mode == "controlled":
			# It joins its rider's turn. If it hasn't acted this round and the rider is acting now, it may still move.
			_order_remove(str(m.id))
			m.init = int(rider.get("init", 0))
			if int(m.get("turn_round", -1)) != int(s.round) and is_turn_of(rider):
				m.turn = new_turn(m)
				m.turn_round = int(s.round)
		else:
			_rejoin_order(m, str(rider.id))
	log_line("%s %s." % [nm(m), "is now controlled by its rider: it moves on %s's turn and can only Dash, Disengage or Dodge" % str(rider.name) if mode == "controlled" \
		else "now acts independently: it takes its own turn, and %s is carried where it goes" % str(rider.name)])
	sync_move(rider)
	return ""

# ---------------------------------------------------------------- artificer and sorcerer (2026-12 audit)

## Revelation in Flesh (Aberrant Mind 14th): what each sorcery point can buy.
const REVELATION := {"see": "see invisible creatures within 60 ft", "fly": "a flying speed equal to your walking speed (hover)",
	"swim": "a swimming speed of twice your walking speed, and water breathing", "ooze": "squeeze through 1-inch gaps; 5 ft of movement slips a grapple or nonmagical restraint"}
const REVELATION_SHORT := {"see": "See invisible", "fly": "Fly", "swim": "Swim", "ooze": "Ooze"}

## Artificer and sorcerer actions from the 2026-12 audit (added to _subclass_actions' list through its mk / gate).
func _art_sorc_actions(c: Dictionary, mk: Callable, gate: Callable) -> Array:
	var f: Dictionary = c.features
	var sp_left: int = res_left(c, "sorcery_points")
	var dc: int = best_spell_dc(c)
	# --- Artificer
	if f.has("right_tool") and c.get("inventory", null) is Array:
		mk.call("right_tool", "The Right Tool for the Job", "long", "self", 0, "An hour of work (it can be part of a rest): a set of artisan's tools of your choice appears in your hands. It lasts until you use this again.", "", 1,
			{"choices": Crafting.all_tools(["artisan"]).map(func(id): return [id, Crafting.tool_name(id)]), "choice_key": "tool", "choice_title": "The Right Tool for the Job: which tools?"})
		gate.call(not s.in_combat, "Takes an hour: not in a fight")
	if f.has("experimental_elixir") and c.get("inventory", null) is Array:
		mk.call("brew_elixir", "Experimental Elixir (spell slot)", "action", "self", 0, "Spend a spell slot of 1st level or higher to make one more experimental elixir of your choice in an empty flask. It loses its magic at your next long rest.", "", 1,
			{"choices": Inventory.ELIXIRS.map(func(k): return [k, "%s: %s" % [str(k).capitalize(), Inventory.ELIXIR_TEXT[k]]]), "choice_key": "elixir", "choice_title": "Experimental Elixir: which one?"})
		gate.call(lowest_slot(c, 1) > 0, "No spell slots left")
	if f.has("explosive_cannon") and _has_cannon(c):
		mk.call("detonate_cannon", "Detonate Eldritch Cannon", "action", "point", 60, "Pick your cannon within 60 ft: it explodes, and each creature within 20 ft of it makes a DEX save (DC %d) or takes 3d8 force damage (half on a success). The cannon is destroyed." % dc)
	# --- Sorcerer
	if f.has("draconic_presence") and not has_tag(c, "draconic_presence"):
		mk.call("draconic_presence", "Draconic Presence", "action", "self", 60, "5 sorcery points, concentration up to 1 minute: each hostile creature that starts its turn within 60 ft makes a WIS save (DC %d) or is charmed (awe) or frightened (fear) until the aura ends. One that saves is immune to it for 24 hours." % dc, "sorcery_points", 5,
			{"choices": [["fear", "Fear: creatures that fail are frightened of you"], ["awe", "Awe: creatures that fail are charmed by you"]], "choice_key": "mode", "choice_title": "Draconic Presence: awe or fear?"})
	if f.has("hound_of_ill_omen"):
		mk.call("hound_of_ill_omen", "Hound of Ill Omen", "bonus", "enemy", 120, "3 sorcery points: a shadowy hound (dire wolf, %d temporary HP) appears beside a creature you can see within 120 ft and hunts only it, for 5 minutes or until one of them drops. While the hound is within 5 ft of it, it has disadvantage on saves against your spells." % (int(c.class_levels.get("sorcerer", 6)) / 2), "sorcery_points", 3)
	if f.has("umbral_form") and not has_tag(c, "umbral_form"):
		mk.call("umbral_form", "Umbral Form", "bonus", "self", 0, "6 sorcery points, 1 minute: resistance to all damage but force and radiant, and you can move through other creatures.", "sorcery_points", 6)
	if f.has("storm_guide"):
		mk.call("storm_guide", "Storm Guide", "action", "self", 20, "Until the end of your next turn: no rain falls within 20 ft of you, or the wind there blows the way you choose.", "", 1,
			{"choices": [["rain", "Stop the rain around you"], ["wind", "Turn the wind around you"]], "choice_key": "mode", "choice_title": "Storm Guide: rain or wind?"})
	if f.has("telepathic_speech"):
		var miles: int = maxi(1, int(c.mods.get("cha", 0)))
		mk.call("telepathic_speech", "Telepathic Speech", "bonus", "creature", 30, "A creature you can see within 30 ft: for %d minutes the two of you can speak telepathically while within %d mile%s of each other (you need a shared language). Ends if you're incapacitated." % [int(c.class_levels.get("sorcerer", 1)), miles, "" if miles == 1 else "s"])
	if f.has("revelation_in_flesh") and not has_tag(c, "revelation"):
		mk.call("revelation_in_flesh", "Revelation in Flesh", "bonus", "self", 0, "10 minutes, 1 sorcery point per benefit: see invisible creatures within 60 ft; fly at your walking speed (hover); swim at twice your walking speed and breathe water; or squeeze through 1-inch gaps and slip grapples for 5 ft of movement.", "", 1,
			{"choices": revelation_choices(sp_left), "choice_key": "forms", "choice_title": "Revelation in Flesh: which benefits (1 sorcery point each)?"})
		gate.call(sp_left >= 1, "No sorcery points left")
	if has_tag(c, "revelation") and "ooze" in _revelation_forms(c) and s.in_combat:
		mk.call("slip_free", "Slip Free (Revelation in Flesh)", "free", "self", 0, "Spend 5 ft of movement to slip out of a grapple or a nonmagical restraint.")
		gate.call(c.effects.any(func(e): return str(e.get("cond", "")) in ["grappled", "restrained"] and str(e.get("spell", "")) == ""), "Nothing nonmagical holds you")
	if f.has("bastion_of_law"):
		var bmax: int = mini(5, sp_left)
		var bopts: Array = []
		for k in range(1, maxi(1, bmax) + 1):
			bopts.append([str(k), "%d sorcery point%s: %d d8 ward" % [k, "" if k == 1 else "s", k]])
		mk.call("bastion_of_law", "Bastion of Law", "action", "ally", 30, "1-5 sorcery points: ward a creature within 30 ft (you too) with that many d8s. When it takes damage it can spend some and take that much less. It lasts until you finish a long rest or ward again.", "", 1,
			{"choices": bopts, "choice_key": "dice", "choice_title": "Bastion of Law: how many sorcery points?"})
		gate.call(sp_left >= 1, "No sorcery points left")
	if f.has("trance_of_order") and not has_tag(c, "trance_of_order"):
		mk.call("trance_of_order", "Trance of Order", "bonus", "self", 0, "1 minute: attack rolls against you can't have advantage, and on your attack rolls, ability checks and saves a d20 of 9 or lower counts as 10. Once per long rest, then for 5 sorcery points.", "", 1, {"alt_res": "trance_of_order", "sp_alt": 5})
		gate.call(res_left(c, "trance_of_order") > 0 or sp_left >= 5, "Used: a long rest, or 5 sorcery points")
	if f.has("clockwork_cavalcade"):
		mk.call("clockwork_cavalcade", "Clockwork Cavalcade", "action", "self_area", 30, "A 30-ft cube from you: up to 100 HP of healing shared among your side in it (the worst hurt first), damaged objects mend, and every spell of 6th level or lower ends on those you choose (your enemies' spells on your side, their own magic on enemies). Once per long rest, then for 7 sorcery points.", "", 1,
			{"alt_res": "clockwork_cavalcade", "sp_alt": 7, "area": {"shape": "cube", "size": 30}})
		gate.call(res_left(c, "clockwork_cavalcade") > 0 or sp_left >= 7, "Used: a long rest, or 7 sorcery points")
	return []

## Every combination of Revelation in Flesh benefits that `sp` sorcery points pay for: [["see+fly", "label"], ...].
func revelation_choices(sp: int) -> Array:
	var keys: Array = REVELATION.keys()
	var out: Array = []
	for mask in range(1, 16):
		var pick: Array = []
		for i in 4:
			if mask & (1 << i):
				pick.append(keys[i])
		if pick.size() > maxi(1, sp):
			continue
		out.append(["+".join(pick), "%s (%d SP)" % [", ".join(pick.map(func(k): return REVELATION_SHORT[k])), pick.size()]])
	out.sort_custom(func(a, b): return str(a[0]).count("+") < str(b[0]).count("+"))
	return out

func _revelation_forms(c: Dictionary) -> Array:
	for e in c.get("effects", []):
		if e.get("tag", "") == "revelation":
			return e.get("forms", [])
	return []

## Checks before anything is spent for the 2026-12 artificer / sorcerer actions ("" = fine).
func _art_sorc_ok(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> String:
	match a.id:
		"right_tool":
			if s.in_combat:
				return "The Right Tool for the Job takes an hour: not in a fight."
			if not str(opts.get("tool", "")) in Crafting.all_tools(["artisan"]):
				return "Pick a set of artisan's tools."
		"brew_elixir":
			if not str(opts.get("elixir", "")) in Inventory.ELIXIRS:
				return "Pick an elixir."
			if lowest_slot(c, 1) <= 0:
				return "Making another elixir takes a spell slot."
		"detonate_cannon":
			var cn: Dictionary = creature_at(cellp)
			if cn.is_empty() or str(cn.get("summoner", "")) != str(c.id) or str(cn.get("cannon", "")) == "" or dist(c, cn) > 60:
				return "Pick one of your cannons within 60 ft."
		"hound_of_ill_omen":
			if t.is_empty() or not alive(t) or int(t.hp) <= 0 or t.id == c.id or not can_see(c, t) or dist(c, t) > 120:
				return "Pick a creature you can see within 120 ft."
		"telepathic_speech":
			if t.is_empty() or t.id == c.id or not alive(t) or not can_see(c, t) or dist(c, t) > 30:
				return "Pick a creature you can see within 30 ft."
		"revelation_in_flesh":
			var forms: Array = Array(str(opts.get("forms", "")).split("+", false))
			if forms.is_empty() or forms.any(func(k): return not REVELATION.has(k)):
				return "Pick at least one benefit."
			if res_left(c, "sorcery_points") < forms.size():
				return "That takes %d sorcery points." % forms.size()
		"bastion_of_law":
			var n := int(str(opts.get("dice", "1")))
			if n < 1 or n > 5:
				return "Spend 1 to 5 sorcery points."
			if res_left(c, "sorcery_points") < n:
				return "That takes %d sorcery points." % n
			if t.is_empty() or not alive(t) or dist(c, t) > 30:
				return "Pick a creature within 30 ft."
		"trance_of_order":
			if res_left(c, "trance_of_order") <= 0 and res_left(c, "sorcery_points") < 5:
				return "Trance of Order needs a long rest or 5 sorcery points."
		"clockwork_cavalcade":
			if res_left(c, "clockwork_cavalcade") <= 0 and res_left(c, "sorcery_points") < 7:
				return "Clockwork Cavalcade needs a long rest or 7 sorcery points."
		"slip_free":
			if not c.effects.any(func(e): return str(e.get("cond", "")) in ["grappled", "restrained"] and str(e.get("spell", "")) == ""):
				return "Nothing nonmagical holds you."
	return ""

## Runs the 2026-12 artificer / sorcerer actions (costs already paid). False when `a` isn't one of them.
func _art_sorc_feature(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> bool:
	match a.id:
		"right_tool":
			for o in all_combatants():
				if o.get("inventory", null) is Array:
					for old in o.inventory.duplicate():
						if old.get("right_tool", false) and str(old.get("conj", "")) == str(c.id):
							o.inventory.erase(old)
							o.gear_dirty = true
			var made: Dictionary = Inventory.add(c, str(opts.tool), 1, {"conj": c.id, "until": 999999999, "right_tool": true})
			c.gear_dirty = true
			log_line("%s works for an hour and %s takes shape in their hands (The Right Tool for the Job)." % [nm(c), Inventory.display_name(made) if not made.is_empty() else "nothing"])
			return true
		"brew_elixir":
			var lv: int = lowest_slot(c, 1)
			spend_slot(c, lv)
			var el: Dictionary = make_elixir(c, str(opts.elixir))
			log_line("%s spends a level %d spell slot on an %s." % [nm(c), lv, Inventory.display_name(el)])
			return true
		"detonate_cannon":
			var cn: Dictionary = creature_at(cellp)
			var cdc: int = int(caster_entry(c, "artificer").get("dc", best_spell_dc(c)))
			log_line("[color=#ffb347]%s detonates the %s![/color]" % [nm(c), str(cn.name)])
			fx("burst", cn.pos, cn.pos, "#ffb347", area_cells(cn, {"shape": "sphere", "size": 20, "at": "square"}, cn.pos, false), "boom")
			var hit: Array = all_combatants().filter(func(o): return o.id != cn.id and alive(o) and o.has("pos") and dist(o, cn) <= 20)
			_vanish(cn, "")
			for o in hit:
				var ok: bool = saving_throw(o, "dex", cdc, c, {"magic": true, "dmg_type": "force"})
				var amt: int = int(Dice.roll("3d8").total)
				if ok:
					amt = 0 if o.get("features", {}).has("evasion") else amt / 2
				elif o.get("features", {}).has("evasion"):
					amt = amt / 2
				if amt > 0:
					apply_damage(o, [{"amount": amt, "type": "force"}], c, {"magic": true})
			return true
		"draconic_presence":
			var mode := str(opts.get("mode", "fear"))
			start_concentration(c, "draconic_presence", "Draconic Presence")
			add_effect(c, {"name": "Draconic Presence (%s)" % mode, "tag": "draconic_presence", "mode": mode, "spell": "draconic_presence", "conc": true, "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "start"})
			log_line("%s exudes an aura of %s (Draconic Presence)." % [nm(c), "awe" if mode == "awe" else "dread"])
			fx("burst", c.pos, c.pos, "#e8b84a", [], "buff")
			return true
		"hound_of_ill_omen":
			for old in all_combatants():
				if str(old.get("hound_of", "")) == str(c.id) and not old.dead:
					_vanish(old, "")
			var hd: Dictionary = summon_creature(c, "dire_wolf", t.pos, {"name": "Hound of Ill Omen", "own_init": true})
			if hd.is_empty():
				log_line("[color=#888]There's no room for the hound near %s.[/color]" % nm(t))
				return true
			hd.hound_target = t.id
			hd.hound_of = c.id
			hd.color = "#3a3550"
			hd.temp_hp = int(c.class_levels.get("sorcerer", 6)) / 2
			hd.summary = "Hound of ill omen of %s, hunting %s" % [c.name, t.name]
			var g: String = new_id("g")
			hd.summon_group = g
			add_effect(c, {"name": "Hound of Ill Omen", "tag": "hound", "summon_group": g, "src": c.id, "rounds": 50, "tick_cid": c.id, "tick_on": "start"})
			enter_initiative(c, [hd])
			log_line("%s calls a hound of ill omen out of the shadows: it fixes on %s." % [nm(c), nm(t)])
			return true
		"umbral_form":
			var rs: Array = Data.DAMAGE_TYPES.filter(func(x): return not x in ["force", "radiant"])
			add_effect(c, {"name": "Umbral Form", "tag": "umbral_form", "src": c.id, "mods": {"resist": rs, "pass_creatures": true}, "rounds": 10, "tick_cid": c.id})
			log_line("%s becomes a shadowy form (Umbral Form)." % nm(c))
			fx("burst", c.pos, c.pos, "#3a3550", [], "buff")
			return true
		"storm_guide":
			var sm := str(opts.get("mode", "rain"))
			remove_effects_where(c, func(e): return e.get("tag", "") == "storm_guide")
			add_effect(c, {"name": "Storm Guide (%s)" % sm, "tag": "storm_guide", "mode": sm, "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			log_line("%s %s (Storm Guide)." % [nm(c), "holds back the rain around them" if sm == "rain" else "turns the wind around them"])
			return true
		"telepathic_speech":
			var mins: int = int(c.class_levels.get("sorcerer", 1))
			for pair in [[c, t], [t, c]]:
				remove_effects_where(pair[0], func(e): return e.get("tag", "") == "telepathic_link" and str(e.get("src", "")) == str(c.id))
				add_effect(pair[0], {"name": "Telepathic link with %s" % str(pair[1].name), "tag": "telepathic_link", "partner": str(pair[1].id), "src": c.id, "rounds": 10 * mins, "tick_cid": c.id})
			log_line("%s opens a telepathic link with %s for %d minute%s (Telepathic Speech)." % [nm(c), nm(t), mins, "" if mins == 1 else "s"])
			return true
		"revelation_in_flesh":
			var forms: Array = Array(str(opts.forms).split("+", false))
			spend_res(c, "sorcery_points", forms.size())
			var mods := {}
			if "see" in forms:
				mods.see_invisible_ft = 60
			if "fly" in forms:
				mods.fly = int(c.speed)
			if "swim" in forms:
				mods.swim = 2 * int(c.speed)
			add_effect(c, {"name": "Revelation in Flesh", "tag": "revelation", "forms": forms, "src": c.id, "mods": mods, "hover": "fly" in forms, "rounds": 100, "tick_cid": c.id})
			sync_move(c)
			log_line("%s's true form ripples into view (Revelation in Flesh: %s)." % [nm(c), ", ".join(forms.map(func(k): return str(REVELATION[k])))])
			return true
		"slip_free":
			var held: Array = c.effects.filter(func(e): return str(e.get("cond", "")) in ["grappled", "restrained"] and str(e.get("spell", "")) == "")
			for e in held:
				remove_effect(c, e.eid)
			c.turn.moved = int(c.turn.get("moved", 0)) + 5
			release_broken_grapples()
			log_line("%s oozes free (Revelation in Flesh)." % nm(c))
			return true
		"bastion_of_law":
			var n := int(str(opts.get("dice", "1")))
			spend_res(c, "sorcery_points", n)
			for o in all_combatants():
				remove_effects_where(o, func(e): return e.get("tag", "") == "bastion" and str(e.get("src", "")) == str(c.id))
			add_effect(t, {"name": "Bastion of Law (%dd8)" % n, "tag": "bastion", "dice": n, "src": c.id, "rounds": 99999, "tick_cid": "none"})
			log_line("%s wards %s with the order of Mechanus: %d d8 to turn aside harm (Bastion of Law)." % [nm(c), nm(t), n])
			fx("burst", t.pos, t.pos, "#d8c27a", [], "buff")
			return true
		"trance_of_order":
			_pay_res_or_slot(c, a)
			add_effect(c, {"name": "Trance of Order", "tag": "trance_of_order", "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s's thoughts align with the order of Mechanus (Trance of Order)." % nm(c))
			return true
		"clockwork_cavalcade":
			_pay_res_or_slot(c, a)
			var cells: Array = area_cells(c, {"shape": "cube", "size": 30}, cellp, true)
			fx("area", c.pos, cellp, "#d8c27a", cells, "buff")
			var inside: Array = creatures_in_cells(cells, c.id)
			log_line("%s summons spirits of order: a cavalcade of clockwork rushes through (Clockwork Cavalcade)." % nm(c))
			# Healing: 100 hit points, the worst hurt on the sorcerer's side first.
			var pool := 100
			var hurt: Array = inside.filter(func(o): return not hostile(c, o) and not o.get("death", {}).get("dead", false) and not o.get("dead", false) and int(o.hp) < eff_max_hp(o))
			hurt.sort_custom(func(x, y): return float(x.hp) / maxf(1.0, float(eff_max_hp(x))) < float(y.hp) / maxf(1.0, float(eff_max_hp(y))))
			for o in hurt:
				if pool <= 0:
					break
				var give: int = mini(pool, eff_max_hp(o) - maxi(0, int(o.hp)))
				pool -= heal_creature(o, give, c, "Clockwork Cavalcade")
			# Spells of 6th level or lower end: the enemy's magic on the sorcerer's side, the enemies' own magic on them.
			var ended := 0
			for o in inside:
				for e in o.effects.duplicate():
					var sid := str(e.get("spell", ""))
					var esp: Dictionary = Data.spell(sid)
					if sid == "" or esp.is_empty() or int(esp.get("level", 0)) <= 0 or int(esp.level) + int(e.get("upl", 0)) > 6 or not e in o.effects:
						continue
					var esrc: Dictionary = C(str(e.get("src", "")))
					var bad: bool = (not hostile(c, o) and not esrc.is_empty() and hostile(c, esrc)) or (hostile(c, o) and (esrc.is_empty() or not hostile(o, esrc)))
					if not bad:
						continue
					o.effects.erase(e)
					ended += 1
					log_line("  %s on %s ends." % [str(e.get("name", esp.name)), nm(o)])
					if e.get("form_effect", false):
						end_wild_shape(o)
					if e.get("conc", false) and not esrc.is_empty() and esrc.conc.get("spell", "") == sid and not _spell_still_active(esrc.id, sid):
						end_concentration(esrc, true)
				sync_move(o)
			refresh_teams()
			if ended == 0:
				log_line("  No spell in the cube needed ending.")
			return true
	return false

## Draconic Presence: a hostile creature starting its turn within 60 ft of the sorcerer's aura saves or is charmed /
## frightened until the aura ends; one that saves is immune to that sorcerer's aura for 24 hours.
func _draconic_presence_check(c: Dictionary) -> void:
	if not alive(c) or int(c.hp) <= 0 or not c.has("pos"):
		return
	for p in all_combatants():
		if not alive(p) or p.id == c.id or not hostile(p, c) or not p.has("pos") or dist(p, c) > 60:
			continue
		var aura: Dictionary = {}
		for e in p.get("effects", []):
			if e.get("tag", "") == "draconic_presence":
				aura = e
		if aura.is_empty():
			continue
		var imm: Dictionary = c.get("dp_immune", {})
		if int(imm.get(p.id, -1)) > int(s.get("clock", 0)) or c.effects.any(func(e): return str(e.get("spell", "")) == "draconic_presence" and str(e.get("src", "")) == str(p.id)):
			continue
		var cond: String = "charmed" if str(aura.get("mode", "fear")) == "awe" else "frightened"
		log_line("%s feels the weight of %s's draconic presence." % [nm(c), nm(p)])
		if saving_throw(c, "wis", best_spell_dc(p), p, {"magic": true, "cond": cond}):
			imm[p.id] = int(s.get("clock", 0)) + 14400
			c.dp_immune = imm
		else:
			add_effect(c, {"name": "Draconic Presence (%s)" % ("awed" if cond == "charmed" else "afraid"), "cond": cond, "spell": "draconic_presence", "conc": true, "src": p.id, "rounds": 10, "tick_cid": p.id, "tick_on": "start"})

## Hounds of Ill Omen fade when their quarry drops to 0 hit points or is gone.
func _hound_check() -> void:
	for o in all_combatants():
		if str(o.get("hound_target", "")) == "" or o.dead:
			continue
		var q: Dictionary = C(str(o.hound_target))
		if q.is_empty() or not alive(q) or int(q.hp) <= 0 or q.get("dead", false):
			_vanish(o, "  [color=#c8a0ff]%s melts back into the shadows: its quarry is down.[/color]" % nm(o))

## Perfected Armor (Guardian 15th): a Huge or smaller creature that ends its turn within 30 ft of the armorer is
## pulled up to 30 ft toward it (STR save against the armorer's spell DC), with the armorer's reaction; ending
## within 5 ft, it takes a melee weapon attack as part of that reaction. Proficiency bonus uses per long rest.
func _guardian_pull(c: Dictionary) -> void:
	if not alive(c) or int(c.hp) <= 0 or not c.has("pos") or int(SIZE_RANK.get(str(c.get("size", "medium")), 2)) > 4:
		return
	for p in enemies_of(c):
		if not fix_ready(p, "perfected_armor") or is_incapacitated(p) or int(p.hp) <= 0 or not p.has("pos") or dist(p, c) > 30 or dist(p, c) <= 5 or not can_see(p, c):
			continue
		if not fix_use(p, "perfected_armor", int(c.hp) >= 10, "%s ends its turn %d ft from %s. Perfected Armor: pull it toward you (STR save) and strike if it lands beside you?" % [c.name, dist(p, c), p.name]):
			continue
		spend_res(p, "perfected_armor")
		use_reaction(p)
		var dc: int = int(caster_entry(p, "artificer").get("dc", best_spell_dc(p)))
		log_line("%s's armor reaches out with magnetic force toward %s (Perfected Armor)." % [nm(p), nm(c)])
		if saving_throw(c, "str", dc, p, {"magic": true}):
			continue
		pull_creature(c, center_of(p), 30)
		if dist(p, c) <= 5 and alive(c):
			var w: Dictionary = best_melee(p)
			if not w.is_empty():
				_attack_with(p, c, w, {"reaction": true})
		return

## Empowered Healing (Divine Soul 6th): a healing spell's dice from the sorcerer or an ally within 5 ft of it can be
## rerolled for 1 sorcery point, once a turn. An automatic sorcerer rerolls the dice below average. Returns the change.
func _empowered_healing(healer: Dictionary, hr: Dictionary) -> int:
	if hr.get("dice", []).is_empty():
		return 0
	for p in all_combatants():
		if not p.get("features", {}).has("empowered_healing") or not alive(p) or not conscious(p) or res_left(p, "sorcery_points") <= 0:
			continue
		if p.id != healer.get("id", "") and (hostile(p, healer) or not p.has("pos") or not healer.has("pos") or dist(p, healer) > 5):
			continue
		if int(p.get("eh_serial", -1)) == int(s.get("turn_serial", 0)) and s.get("in_combat", false):
			continue
		var low: Array = hr.dice.filter(func(fd): return float(fd.v) < (float(fd.s) + 1.0) / 2.0)
		if low.is_empty() or not fix_use(p, "empowered_healing", true, "%s's healing dice came up %s. Empowered Healing: 1 sorcery point to reroll the low ones?" % [str(healer.get("name", "?")), ", ".join(hr.dice.map(func(fd): return str(fd.v)))]):
			continue
		spend_res(p, "sorcery_points")
		p.eh_serial = int(s.get("turn_serial", 0))
		var diff := 0
		for fd in low:
			var nv: int = Dice.d(int(fd.s))
			diff += nv - int(fd.v)
		log_line("  %s's divine magic surges through the healing (Empowered Healing: %+d)." % [nm(p), diff])
		return diff
	return 0

## One Experimental Elixir from alchemist `c`, in its pack.
func make_elixir(c: Dictionary, kind: String) -> Dictionary:
	var extra := {"elixir": kind, "elixir_by": c.id, "eint": maxi(1, int(c.mods.get("int", 0)))}
	if c.get("features", {}).has("restorative_reagents"):
		extra.reag = true
	var e: Dictionary = Inventory.add(c, "experimental_elixir", 1, extra)
	c.gear_dirty = true
	return e

## A long rest for alchemist `c`: its old elixirs lose their magic and new random ones are made (1 at 3rd level,
## 2 at 6th, 3 at 15th).
func _brew_elixirs(c: Dictionary) -> void:
	if not c.get("features", {}).has("experimental_elixir") or not c.get("inventory", null) is Array:
		return
	for o in all_combatants():
		if o.get("inventory", null) is Array:
			for old in o.inventory.duplicate():
				if str(old.get("elixir_by", "")) == str(c.id):
					o.inventory.erase(old)
					o.gear_dirty = true
	var lv: int = int(c.class_levels.get("artificer", 3))
	var n: int = 3 if lv >= 15 else (2 if lv >= 6 else 1)
	var made: PackedStringArray = []
	for i in n:
		var kind: String = Inventory.ELIXIRS[Dice.d(6) - 1]
		make_elixir(c, kind)
		made.append(kind.capitalize())
	log_line("%s brews %s (Experimental Elixir)." % [nm(c), ", ".join(made)])

# ---------------------------------------------------------------- druid and monk (2026-12 audit)

## Elemental Wild Shape (Circle of the Moon 10th): the four forms.
const ELEMENTAL_FORMS := ["air_elemental", "earth_elemental", "fire_elemental", "water_elemental"]

## Druid and monk actions from the 2026-12 audit (added to _subclass_actions' list through its mk / gate).
func _druid_monk_actions(c: Dictionary, mk: Callable, gate: Callable) -> Array:
	var f: Dictionary = c.features
	var t: Dictionary = c.get("turn", {})
	var ki: int = res_left(c, "ki")
	# --- Druid
	if f.has("elemental_wild_shape") and c.form.is_empty():
		var forms: Array = ELEMENTAL_FORMS.filter(func(m): return not Data.monster(m).is_empty()).map(func(m): return [m, str(Data.monster(m).name)])
		mk.call("elemental_wild_shape", "Elemental Wild Shape", "bonus" if f.has("combat_wild_shape") else "action", "self", 0, "Spend two uses of Wild Shape: become an air, earth, fire or water elemental.", "wild_shape", 2,
			{"choices": forms, "choice_key": "form", "choice_title": "Elemental Wild Shape: which elemental?"})
	if f.has("spreading_spores") and has_tag(c, "symbiotic"):
		mk.call("spreading_spores", "Spreading Spores", "bonus", "point", 30, "While Symbiotic Entity lasts: fill a 10-ft cube within 30 ft with spores for 1 minute. Another creature that moves into it or starts its turn there makes a CON save (DC %d) or takes your Halo of Spores damage (once a turn). While it lasts you can't use the Halo of Spores reaction. A new cube replaces the old." % best_spell_dc(c), "", 1,
			{"area": {"shape": "cube", "size": 10}})
		if not _spores_zone(c).is_empty():
			mk.call("dismiss_spores", "Dismiss Spreading Spores", "bonus", "self", 0, "The cube of spores disappears, and your Halo of Spores reaction is free again.")
	# --- Monk
	if f.has("flurry_of_healing_and_harm") and f.has("hand_of_healing"):
		mk.call("flurry_heal", "Flurry of Blows: Hands of Healing", "bonus", "ally", 5, "1 ki (the Flurry's): replace the strikes of a Flurry of Blows with Hand of Healing (1d%d + WIS each) on a creature within 5 ft, at no further ki." % int(c.vals.get("martial_die", 6)), "ki", 1,
			{"choices": [["two", "Two Hands of Healing"], ["one", "One Hand of Healing, then one unarmed strike at the nearest enemy in reach"]], "choice_key": "mode", "choice_title": "Flurry of Healing and Harm"})
		gate.call(not s.in_combat or t.get("attacked", false), "Take the Attack action first")
	if f.has("hand_of_ultimate_mercy"):
		mk.call("hand_of_ultimate_mercy", "Hand of Ultimate Mercy", "action", "ally_dead", 5, "5 ki: touch the body of a creature that died within the last 24 hours. It returns to life with 4d10 + %d hit points, no longer blinded, deafened, paralyzed, poisoned or stunned. Once per long rest." % int(c.mods.get("wis", 0)), "hand_of_ultimate_mercy", 1, {"long_dead": true})
		gate.call(ki >= 5, "Needs 5 ki")
	if f.has("sharpen_the_blade"):
		var sopts: Array = []
		var seen := {}
		for a in c.attacks:
			var wid := str(a.get("weapon", ""))
			if not a.get("kensei", false) or seen.has(wid) or int(a.get("wb", 0)) > 0:
				continue
			seen[wid] = true
			for n in range(1, mini(3, maxi(1, ki)) + 1):
				sopts.append(["%s|%d" % [wid, n], "%s +%d (%d ki)" % [str(Data.item(wid).get("name", a.name)), n, n]])
		mk.call("sharpen_the_blade", "Sharpen the Blade", "bonus", "self", 0, "Spend 1 to 3 ki: one kensei weapon you carry gets that bonus to attack and damage rolls for 1 minute (not a weapon that already has a bonus). A new use replaces the old.", "", 1,
			{"choices": sopts, "choice_key": "sharpen", "choice_title": "Sharpen the Blade: which weapon, how much ki?"})
		gate.call(ki >= 1 and not sopts.is_empty(), "No ki left" if ki < 1 else "No kensei weapon without a bonus")
	if f.has("visage_of_the_astral_self") and not has_tag(c, "astral_visage"):
		var vis := "see normally in darkness, magical or not, out to 120 ft; advantage on Insight and Intimidation checks; your voice can be heard only by one creature within 60 ft, or carry 600 ft"
		mk.call("astral_visage", "Visage of the Astral Self", "bonus", "self", 0, "1 ki, 10 minutes: %s." % vis, "ki", 1)
		if f.has("arms_of_the_astral_self") and not has_tag(c, "astral_arms"):
			mk.call("astral_arms_visage", "Arms and Visage of the Astral Self", "bonus", "self", 10, "2 ki, 10 minutes: summon the arms (unarmed strikes use WIS, reach 10 ft, force damage; creatures within 10 ft save or take 2 martial arts dice) and the visage together: %s." % vis, "ki", 2)
	if f.has("awakened_astral_self") and not has_tag(c, "awakened_astral"):
		mk.call("awakened_astral_self", "Awakened Astral Self", "bonus", "self", 10, "5 ki, 10 minutes: arms, visage and body of your astral self together. +2 AC, and Extra Attack makes three attacks with the astral arms instead of two.", "ki", 5)
	return []

## Checks before anything is spent for the 2026-12 druid / monk actions ("" = fine).
func _druid_monk_ok(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> String:
	match a.id:
		"elemental_wild_shape":
			if not c.form.is_empty():
				return "Revert to your own form first."
			if not str(opts.get("form", ELEMENTAL_FORMS[0])) in ELEMENTAL_FORMS or Data.monster(str(opts.get("form", ELEMENTAL_FORMS[0]))).is_empty():
				return "Pick an air, earth, fire or water elemental."
		"spreading_spores":
			if not has_tag(c, "symbiotic"):
				return "Spreading Spores needs Symbiotic Entity."
			if not in_bounds(cellp):
				return "Pick a point within 30 ft."
		"flurry_heal":
			if t.is_empty() or not alive(t) or t.get("death", {}).get("dead", false) or hostile(c, t) or dist(c, t) > 5:
				return "Pick a creature within 5 ft to heal."
			if str(t.get("type", "")) in ["undead", "construct"] and false:
				return ""
		"hand_of_ultimate_mercy":
			if res_left(c, "ki") < 5:
				return "Hand of Ultimate Mercy takes 5 ki."
			if t.is_empty() or not t.get("death", {}).get("dead", false) or t.get("dead", false):
				return "Pick the body of a dead creature within 5 ft."
			if int(s.get("clock", 0)) - int(t.death.get("died_at", s.get("clock", 0))) > 14400:
				return "%s died more than 24 hours ago." % str(t.name)
		"sharpen_the_blade":
			var bits: PackedStringArray = str(opts.get("sharpen", "")).split("|")
			if bits.size() != 2 or not c.attacks.any(func(x): return x.get("kensei", false) and str(x.get("weapon", "")) == bits[0] and int(x.get("wb", 0)) <= 0):
				return "Pick a kensei weapon that has no bonus of its own."
			var n := int(bits[1])
			if n < 1 or n > 3:
				return "Spend 1 to 3 ki."
			if res_left(c, "ki") < n:
				return "That takes %d ki." % n
	return ""

## Runs the 2026-12 druid / monk actions (costs already paid). False when `a` isn't one of them.
func _druid_monk_feature(c: Dictionary, a: Dictionary, t: Dictionary, targets: Array, cellp: Vector2i, opts: Dictionary) -> bool:
	match a.id:
		"elemental_wild_shape":
			var mid := str(opts.get("form", ELEMENTAL_FORMS[0]))
			var m: Dictionary = Data.monster(mid)
			c.form = CombatantFactory.wild_shape_form(mid)
			var mods := {}
			if not (m.get("resist", []) as Array).is_empty():
				mods.resist = m.resist.duplicate()
			if not (m.get("immune", []) as Array).is_empty():
				mods.immune = m.immune.duplicate()
			if not (m.get("condition_immune", []) as Array).is_empty():
				mods.cond_immune = m.condition_immune.duplicate()
			if int(m.get("fly", 0)) > 0:
				mods.fly = int(m.fly)
			add_effect(c, {"name": "Wild Shape (%s)" % str(m.name), "tag": "wild_shape", "form_effect": true, "src": c.id, "mods": mods, "hover": int(m.get("fly", 0)) > 0,
				"rounds": 600 * maxi(1, int(c.class_levels.get("druid", 10)) / 2), "tick_cid": c.id})
			sync_move(c)
			log_line("%s spends two uses of Wild Shape and becomes %s [b]%s[/b]!" % [nm(c), "an" if str(m.name).left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a", str(m.name)])
			fx("burst", c.pos, c.pos, "#7fdc7f")
			return true
		"spreading_spores":
			s.zones = s.zones.filter(func(z): return str(z.get("spores", "")) != str(c.id))
			var lv: int = int(c.class_levels.get("druid", 10))
			var die: String = Dice.times("1d4" if lv < 6 else ("1d6" if lv < 10 else ("1d8" if lv < 14 else "1d10")), 2)
			var area := {"shape": "cube", "size": 10}
			s.zones.append({"zid": new_id("z"), "src": c.id, "spell": "", "name": "Spreading Spores", "cells": area_cells(c, area, cellp, false),
				"data": {"trigger": "start_turn", "save": "con", "damage": [{"dice": die, "type": "necrotic"}], "not_caster": true},
				"dc": best_spell_dc(c), "upl": 0, "conc": false, "rounds": 10, "color": "#8a9a5b", "center": cellp, "area": area, "self_area": false, "spores": str(c.id)})
			fx("area", c.pos, cellp, "#8a9a5b", area_cells(c, area, cellp, false), "buff")
			log_line("%s hurls a cloud of spores: it hangs in a 10-ft cube for a minute (Spreading Spores, %s necrotic, CON save DC %d)." % [nm(c), die, best_spell_dc(c)])
			return true
		"dismiss_spores":
			s.zones = s.zones.filter(func(z): return str(z.get("spores", "")) != str(c.id))
			log_line("%s lets the cloud of spores settle." % nm(c))
			return true
		"flurry_heal":
			c.turn.flurry = true
			var heals: int = 1 if str(opts.get("mode", "two")) == "one" else 2
			log_line("%s turns a Flurry of Blows into healing touches (Flurry of Healing and Harm)." % nm(c))
			for i in heals:
				heal_creature(t, Dice.roll("1d%d+%d" % [int(c.vals.martial_die), int(c.mods.wis)]).total, c, "Hand of Healing")
			if heals == 1:
				var ua: Dictionary = _unarmed(c)
				var foe: Dictionary = {}
				for o in enemies_of(c):
					if alive(o) and int(o.hp) > 0 and dist(c, o) <= int(ua.get("reach", 5)) and (foe.is_empty() or dist(c, o) < dist(c, foe)):
						foe = o
				if foe.is_empty():
					log_line("  No enemy is in reach for the strike.")
				else:
					_attack_with(c, foe, ua, {"flurry": true})
			return true
		"hand_of_ultimate_mercy":
			spend_res(c, "ki", 5)
			t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			t.hp = mini(eff_max_hp(t), Dice.roll("4d10").total + int(c.mods.get("wis", 0)))
			remove_effects_where(t, func(e): return str(e.get("cond", "")) in ["blinded", "deafened", "paralyzed", "poisoned", "stunned"])
			sync_move(t)
			fx("burst", t.pos, t.pos, "#7fdc7f", [], "buff")
			log_line("%s lays a hand on %s (Hand of Ultimate Mercy): %s returns to life with %d hit points." % [nm(c), nm(t), nm(t), int(t.hp)])
			return true
		"sharpen_the_blade":
			var bits: PackedStringArray = str(opts.get("sharpen", "")).split("|")
			var n := int(bits[1])
			spend_res(c, "ki", n)
			remove_effects_where(c, func(e): return e.get("tag", "") == "sharpen_the_blade")
			var wname := str(Data.item(bits[0]).get("name", bits[0]))
			add_effect(c, {"name": "Sharpen the Blade (%s +%d)" % [wname, n], "tag": "sharpen_the_blade", "weapon": bits[0], "bonus": n, "src": c.id, "rounds": 10, "tick_cid": c.id})
			log_line("%s spends %d ki honing the %s: +%d to attack and damage for a minute (Sharpen the Blade)." % [nm(c), n, wname.to_lower(), n])
			return true
		"astral_visage":
			_astral_visage(c)
			return true
		"astral_arms_visage":
			var aa: Dictionary = a.duplicate(true)
			aa.id = "astral_arms"
			_subclass_feature(c, aa, t, targets, cellp, opts)
			_astral_visage(c)
			return true
		"awakened_astral_self":
			if not has_tag(c, "astral_arms"):
				var aa2: Dictionary = a.duplicate(true)
				aa2.id = "astral_arms"
				_subclass_feature(c, aa2, t, targets, cellp, opts)
			if not has_tag(c, "astral_visage"):
				_astral_visage(c)
			add_effect(c, {"name": "Awakened Astral Self", "tag": "awakened_astral", "src": c.id, "mods": {"ac": 2}, "rounds": 100, "tick_cid": c.id})
			log_line("%s's astral self wakes in full: arms, visage and body (+2 AC, three attacks with Extra Attack)." % nm(c))
			fx("burst", c.pos, c.pos, "#9fd0ff", [], "buff")
			return true
	return false

func _astral_visage(c: Dictionary) -> void:
	remove_effects_where(c, func(e): return e.get("tag", "") == "astral_visage")
	add_effect(c, {"name": "Visage of the Astral Self", "tag": "astral_visage", "src": c.id, "rounds": 100, "tick_cid": c.id})
	log_line("%s's face is veiled by an astral visage: it sees through any darkness within 120 ft, and reads and cows others with ease." % nm(c))

## The cube of Spreading Spores `d` has out, or {}.
func _spores_zone(d: Dictionary) -> Dictionary:
	for z in s.get("zones", []):
		if str(z.get("spores", "")) != "" and str(z.spores) == str(d.get("id", "?")):
			return z
	return {}

## Spreading Spores ends with Symbiotic Entity (or with its druid).
func _spores_check() -> void:
	for z in s.zones.duplicate():
		if str(z.get("spores", "")) == "":
			continue
		var d: Dictionary = C(str(z.spores))
		if d.is_empty() or not alive(d) or int(d.hp) <= 0 or not has_tag(d, "symbiotic"):
			s.zones.erase(z)
			log_line("The cloud of spores settles (Symbiotic Entity has ended).")

## Mighty Summoner (Shepherd 6th): a beast or fey the druid summons or creates with a spell has 2 more hit points
## per Hit Die, and its natural weapons count as magical. (Every spell-summoned creature is marked `by_spell`:
## Guardian Spirit looks for it.)
func _mighty_summoner(c: Dictionary, made: Array) -> void:
	for o in made:
		o.by_spell = true
	if not c.get("features", {}).has("mighty_summoner"):
		return
	var n := 0
	for o in made:
		if not str(o.get("type", "")) in ["beast", "fey"]:
			continue
		var hd: int = int(str(Data.monster(str(o.get("monster_id", ""))).get("hit_dice", "0")).get_slice("d", 0))
		if hd > 0:
			o.max_hp = int(o.max_hp) + 2 * hd
			o.hp = o.max_hp
		for atk in o.get("attacks", []):
			atk.magic = true
		o.mighty = true
		n += 1
	if n > 0:
		log_line("  Mighty Summoner: %s 2 more hit points per Hit Die, and natural weapons that count as magical." % ("it has" if n == 1 else "they have"))

## Guardian Spirit (Shepherd 10th): a beast or fey the druid summoned with a spell that ends its turn in the
## Spirit Totem's aura regains hit points equal to half the druid level.
func _guardian_spirit(c: Dictionary) -> void:
	if not c.get("by_spell", false) or not str(c.get("type", "")) in ["beast", "fey"] or not alive(c) or int(c.hp) <= 0 or int(c.hp) >= eff_max_hp(c) or not c.has("pos"):
		return
	var d: Dictionary = C(str(c.get("summoner", "")))
	if d.is_empty() or not d.get("features", {}).has("guardian_spirit"):
		return
	for e in d.get("effects", []):
		if e.get("tag", "") == "spirit_totem" and e.get("at", null) is Vector2i and cheb(c.pos, e.at) * 5 <= 30:
			heal_creature(c, maxi(1, int(d.class_levels.get("druid", 10)) / 2), d, "Guardian Spirit")
			return

## Faithful Summons (Shepherd 14th), once per long rest: when the druid drops to 0 hit points, four beasts of
## challenge rating 2 or lower (the sheet's pick) appear within 20 ft, as if by Conjure Animals at 9th level
## (fey spirits, no concentration). They last an hour and fight for the druid.
func _faithful_summons(t: Dictionary) -> void:
	if not t.get("features", {}).has("faithful_summons") or res_left(t, "faithful_summons") <= 0 or not t.has("pos"):
		return
	var mid: String = Rules.faithful_beast(t.get("choices", {}))
	if mid == "":
		return
	var made: Array = []
	for i in 4:
		var o: Dictionary = summon_creature(t, mid, t.pos, {"spirit": "fey", "dismissable": false})
		if o.is_empty():
			break
		made.append(o)
	if made.is_empty():
		return
	spend_res(t, "faithful_summons")
	var g: String = new_id("g")
	for o in made:
		o.summon_group = g
	log_line("[color=#8fd07a]As %s falls, the spirits of the wild answer: %d %s appear to protect them (Faithful Summons).[/color]" % [nm(t), made.size(), str(Data.monster(mid).get("name", mid)).to_lower() + ("s" if made.size() > 1 else "")])
	_mighty_summoner(t, made)
	add_effect(t, {"name": "Faithful Summons", "tag": "summon_timer", "src": t.id, "summon_group": g, "rounds": 600, "tick_cid": t.id, "tick_on": "start"})
	enter_initiative(t, made)
	fx("burst", made[0].pos, made[0].pos, "#8fd07a", [], "buff")

## The druid's wildfire spirit, if one is out.
func _wildfire_spirit_of(c: Dictionary) -> Dictionary:
	for o in all_combatants():
		if o.get("wildfire", false) and str(o.get("summoner", "")) == str(c.get("id", "?")) and not o.dead and int(o.hp) > 0 and o.has("pos"):
			return o
	return {}

## Enhanced Bond (Wildfire 6th): whether spell `a` (range other than self) can reach cell `p` (creature `t`, or {})
## from the druid's wildfire spirit.
func _cast_from_spirit(c: Dictionary, a: Dictionary, p: Vector2i, t: Dictionary) -> bool:
	if not c.features.has("enhanced_bond") or a.has("bead") or int(a.get("range", 0)) <= 0:
		return false
	var sp: Dictionary = _wildfire_spirit_of(c)
	if sp.is_empty():
		return false
	var d: int = cheb(sp.pos, p) * 5 if t.is_empty() else dist_to_cell(t, sp.pos)
	return d <= int(a.range) and los_cells(sp.pos, p)

## Blazing Revival (Wildfire 14th), once per long rest: dropping to 0 hit points with the wildfire spirit within
## 120 ft, the druid lets the spirit burn out instead: it regains half its hit points and stands.
func _blazing_revival(t: Dictionary) -> bool:
	if not t.get("features", {}).has("blazing_revival") or res_left(t, "blazing_revival") <= 0 or not t.has("pos"):
		return false
	var sp: Dictionary = _wildfire_spirit_of(t)
	if sp.is_empty() or dist(t, sp) > 120:
		return false
	var hp_s: int = t.hp
	t.hp = 1
	var yes: bool = fix_use(t, "blazing_revival", true, "%s drops to 0 hit points. Blazing Revival: let your wildfire spirit burn out to regain half your hit points and stay up?" % t.name)
	t.hp = hp_s
	if not yes:
		return false
	spend_res(t, "blazing_revival")
	_vanish(sp, "  [color=#ff7a2f]The wildfire spirit pours its flame into %s and gutters out (Blazing Revival).[/color]" % nm(t))
	t.hp = maxi(1, eff_max_hp(t) / 2)
	remove_effects_where(t, func(e): return str(e.get("cond", "")) == "prone")
	log_line("  [color=#ffd166]%s rises from the flames with %d hit points![/color]" % [nm(t), int(t.hp)])
	float_text(t.id, "Blazing Revival!", "#ff7a2f")
	return true

## Fungal Infestation (Spores 6th): when a Small or Medium beast or humanoid dies within 10 ft of the druid, its
## reaction raises the body as a zombie with 1 hit point. It acts right after the druid, for the druid's side, for
## an hour. Wisdom modifier times per long rest.
func _fungal_infestation(t: Dictionary) -> void:
	if t.get("vanishes", false) or t.get("echo", false) or t.get("raised", false) or t.get("fungal", false) or not t.has("pos"):
		return
	if not str(t.get("type", "")) in ["beast", "humanoid"] or not str(t.get("size", "medium")) in ["small", "medium"] or Data.monster("zombie").is_empty():
		return
	for p in all_combatants():
		if p.id == t.id or not fix_ready(p, "fungal_infestation") or is_incapacitated(p) or not p.has("pos") or dist_to_cell(p, t.pos) > 10:
			continue
		if not fix_use(p, "fungal_infestation", true, "%s dies within 10 ft of %s. Fungal Infestation: use your reaction to raise it as a zombie with 1 hit point (%d left)?" % [t.name, p.name, res_left(p, "fungal_infestation")]):
			continue
		var o: Dictionary = summon_creature(p, "zombie", t.pos, {"name": "Fungal Zombie", "dismissable": false})
		if o.is_empty():
			return
		spend_res(p, "fungal_infestation")
		use_reaction(p)
		t.raised = true
		o.hp = 1
		o.fungal = true
		o.summary = "Fungal zombie raised from %s by %s" % [str(t.name), str(p.name)]
		var g: String = new_id("g")
		o.summon_group = g
		add_effect(p, {"name": "Fungal Infestation (%s)" % str(o.name), "tag": "summon_timer", "src": p.id, "summon_group": g, "rounds": 600, "tick_cid": p.id, "tick_on": "start"})
		enter_initiative(p, [o])
		fx("burst", o.pos, o.pos, "#8a9a5b", [], "buff")
		log_line("  [color=#8a9a5b]Spores burst from %s's body and it lurches up as a zombie with 1 hit point, serving %s for an hour (Fungal Infestation).[/color]" % [nm(t), nm(p)])
		return

## Cauterizing Flames (Wildfire 10th): a Small or larger creature that dies within 30 ft of the druid or its
## wildfire spirit leaves a spectral flame in its space for a minute.
func _cauterizing_flame(t: Dictionary) -> void:
	if not s.get("in_combat", false) or not t.has("pos") or t.get("vanishes", false) or t.get("echo", false) or size_rank(t) < 1:
		return
	for p in all_combatants():
		if p.id == t.id or not p.get("features", {}).has("cauterizing_flames") or not alive(p) or not p.has("pos"):
			continue
		var sp: Dictionary = _wildfire_spirit_of(p)
		if dist_to_cell(p, t.pos) > 30 and (sp.is_empty() or dist_to_cell(sp, t.pos) > 30):
			continue
		if s.zones.any(func(z): return str(z.get("flame", "")) == str(p.id) and z.get("center", null) == t.pos):
			continue
		s.zones.append({"zid": new_id("z"), "src": p.id, "spell": "", "name": "Spectral flame", "cells": occupied_cells(t), "data": {"trigger": "none"},
			"dc": 0, "upl": 0, "conc": false, "rounds": 10, "color": "#ff7a2f", "center": t.pos, "area": {}, "self_area": false, "flame": str(p.id)})
		log_line("  [color=#ff7a2f]A spectral flame flickers where %s fell (Cauterizing Flames).[/color]" % nm(t))

## A creature the druid can see enters a spectral flame: the druid's reaction puts the flame out to heal it, or to
## burn it (an enemy), for 2d10 + WIS. Proficiency bonus times per long rest.
func _cauterizing_enter(c: Dictionary, from: Vector2i, to: Vector2i) -> void:
	if not alive(c) or int(c.hp) <= 0:
		return
	for z in s.zones.duplicate():
		var pid := str(z.get("flame", ""))
		if pid == "" or not _in_zone(z, c, to) or _in_zone(z, c, from):
			continue
		var p: Dictionary = C(pid)
		if p.is_empty() or not fix_ready(p, "cauterizing_flames") or is_incapacitated(p) or (p.id != c.id and not can_see(p, c)):
			continue
		var foe: bool = hostile(p, c)
		var missing: int = eff_max_hp(c) - int(c.hp)
		if not foe and missing <= 0:
			continue
		var wis: int = int(p.mods.get("wis", 0))
		if not fix_use(p, "cauterizing_flames", foe or missing >= 8 or int(c.hp) * 2 <= eff_max_hp(c),
				"%s steps into a spectral flame. Cauterizing Flames: use your reaction to %s (2d10 + %d)? %d left." % [c.name, "burn it" if foe else "heal it", wis, res_left(p, "cauterizing_flames")]):
			continue
		spend_res(p, "cauterizing_flames")
		use_reaction(p)
		s.zones.erase(z)
		var amt: int = Dice.roll("2d10").total + wis
		fx("burst", to, to, "#ff7a2f", [], "fire")
		if foe:
			log_line("%s's spectral flame flares around %s (Cauterizing Flames)." % [nm(p), nm(c)])
			apply_damage(c, [{"amount": amt, "type": "fire"}], p, {"magic": true})
		else:
			log_line("%s's spectral flame folds itself around %s (Cauterizing Flames)." % [nm(p), nm(c)])
			heal_creature(c, amt, p, "Cauterizing Flames")
		return

## Redirect Attack (Tipsy Sway, Drunken Master 6th): `c`'s melee attack missed the monk `t`; 1 ki and the monk's
## reaction make it hit another creature within 5 ft of the monk instead (an enemy of the monk's, the weakest;
## never the attacker). True when the attack was turned.
func _tipsy_sway(c: Dictionary, t: Dictionary, atk: Dictionary, power: bool, opts: Dictionary) -> bool:
	if not atk.get("melee", true) or not hostile(c, t) or not fix_ready(t, "tipsy_sway") or is_incapacitated(t) or not t.has("pos"):
		return false
	var best: Dictionary = {}
	for o in all_combatants():
		if o.id == c.id or o.id == t.id or not alive(o) or int(o.hp) <= 0 or not o.has("pos") or not hostile(t, o) or dist(t, o) > 5 or not can_see(t, o):
			continue
		if best.is_empty() or int(o.hp) < int(best.hp):
			best = o
	if best.is_empty():
		return false
	if not fix_use(t, "tipsy_sway", true, "%s's attack misses %s. Tipsy Sway: spend 1 ki and your reaction to make it hit %s instead?" % [c.name, t.name, best.name]):
		return false
	spend_res(t, "ki")
	use_reaction(t)
	log_line("%s sways aside and %s's blow lands on %s instead (Tipsy Sway)!" % [nm(t), nm(c), nm(best)])
	_attack_hit(c, best, atk, {"hit": true, "crit": false, "nat": 0, "total": 0, "ac": 0, "adv": 0, "target": best}, power, opts)
	return true

## Opportunist (Way of Shadow 17th): `t` was hit by `c`'s attack; a shadow monk within 5 ft of `t` (not the
## attacker) uses its reaction for a melee attack against it.
func _opportunist(c: Dictionary, t: Dictionary) -> void:
	if not s.get("in_combat", false) or not t.has("pos"):
		return
	for p in all_combatants():
		if not alive(t) or int(t.hp) <= 0:
			return
		if p.id == c.id or p.id == t.id or not fix_ready(p, "opportunist") or is_incapacitated(p) or not p.has("pos") or not hostile(p, t):
			continue
		var w: Dictionary = best_melee(p)
		if w.is_empty() or dist(p, t) > 5 or dist(p, t) > int(w.get("reach", 5)):
			continue
		if not fix_use(p, "opportunist", true, "%s is hit by %s's attack within 5 ft of %s. Opportunist: use your reaction to strike it?" % [t.name, c.name, p.name]):
			continue
		use_reaction(p)
		log_line("%s strikes while %s reels (Opportunist)!" % [nm(p), nm(t)])
		_attack_with(p, t, w, {"opportunity": true})


# ---------------------------------------------------------------- warlock, and the last flavour leftovers (2026-12 audit)

## Know Your Enemy (Battle Master 7th): the traits a fighter can compare.
const KYE_TRAITS := [["str", "Strength score"], ["dex", "Dexterity score"], ["con", "Constitution score"], ["int", "Intelligence score"],
	["wis", "Wisdom score"], ["cha", "Charisma score"], ["ac", "Armor Class"], ["hp", "Current hit points"],
	["levels", "Total class levels"], ["fighter", "Fighter class levels"]]

## Limited Wish (Genie 14th): spells of 1st to 6th level with a casting time of 1 action, from any class: [[id, label]].
var _wish_list: Array = []
func limited_wish_choices() -> Array:
	if _wish_list.is_empty():
		var rows: Array = []
		for sp in Data.spells.values():
			var lv := int(sp.get("level", 0))
			if lv >= 1 and lv <= 6 and str(sp.get("casting_time", "")) == "action":
				rows.append(sp)
		rows.sort_custom(func(a, b):
			if int(a.level) != int(b.level):
				return int(a.level) < int(b.level)
			return str(a.name) < str(b.name))
		_wish_list = rows.map(func(sp): return [str(sp.id), "%s (level %d)" % [str(sp.name), int(sp.level)]])
	return _wish_list

## The spells a Wish can copy (a Luck Blade's wish: 8th level or lower, a casting time of 1 action): [[id, label]].
func wish_choices(max_level: int) -> Array:
	var rows: Array = []
	for sp in Data.spells.values():
		var lv := int(sp.get("level", 0))
		if lv >= 1 and lv <= max_level and str(sp.get("casting_time", "")) == "action":
			rows.append(sp)
	rows.sort_custom(func(a, b):
		if int(a.level) != int(b.level):
			return int(a.level) < int(b.level)
		return str(a.name) < str(b.name))
	return rows.map(func(sp): return [str(sp.id), "%s (level %d)" % [str(sp.name), int(sp.level)]])

func _warlock_dc(c: Dictionary) -> int:
	for e in c.get("casting", []):
		if str(e.get("class", "")) == "warlock":
			return int(e.dc)
	return best_spell_dc(c)

## Bottled Respite (Genie 1st): whether `c` is inside a genie's vessel, and whose (the warlock's id, or "").
func vessel_of(c: Dictionary) -> String:
	for e in c.get("effects", []):
		if e.get("tag", "") == "in_vessel":
			return str(e.get("src", ""))
	return ""

func in_vessel(c: Dictionary) -> bool:
	return vessel_of(c) != ""

## Warlock actions from the 2026-12 audit (patrons and the warlock's own features), with the fighter leftovers.
func _warlock_actions(c: Dictionary, mk: Callable, gate: Callable) -> Array:
	var f: Dictionary = c.features
	var pb: int = int(c.prof)
	if f.has("eldritch_master"):
		mk.call("eldritch_master", "Eldritch Master", "long", "self", 0, "Spend a minute pleading with your patron (not in a fight): every expended Pact Magic slot comes back. Once per long rest.", "eldritch_master")
		gate.call(int(c.get("pact_used", 0)) > 0, "No Pact Magic slot is spent")
		gate.call(not s.in_combat, "Takes a minute of pleading: not in a fight")
	if f.has("dark_delirium"):
		mk.call("dark_delirium", "Dark Delirium", "action", "creature", 60, "A creature you can see within 60 ft: WIS save (DC %d) or it is charmed or frightened by you for 1 minute (your concentration), lost in a misty illusion where it perceives only itself and you: it can't harm anyone else. Any damage ends it. Once per short rest." % _warlock_dc(c), "dark_delirium", 1,
			{"choices": [["charmed", "Charmed (it can't harm you either)"], ["frightened", "Frightened of you"]], "choice_key": "mode", "choice_title": "Dark Delirium: charmed or frightened?"})
	if f.has("create_thrall"):
		mk.call("create_thrall", "Create Thrall", "action", "creature", 5, "Touch an incapacitated humanoid: it is charmed by you until Remove Curse is cast on it or you use this again, and won't harm you or your allies. You can speak with it telepathically (the DM plays it).")
	if f.has("limited_wish"):
		mk.call("limited_wish", "Limited Wish", "free", "self", 0, "Name a spell of 6th level or lower from any class with a casting time of 1 action. It joins your spells once as \"(Limited Wish)\": cast it with its action, with no slot and no components. Afterwards Limited Wish needs 1d4 long rests.", "", 1,
			{"choices": limited_wish_choices(), "choice_key": "spell", "choice_title": "Limited Wish: which spell?"})
		var ww: int = int(c.get("wish_wait", 0))
		gate.call(res_left(c, "limited_wish") > 0, ("Used: back after %d more long rest%s" % [ww, "" if ww == 1 else "s"]) if ww > 0 else "Used: back after a long rest")
	if f.has("fathomless_plunge"):
		mk.call("fathomless_plunge", "Fathomless Plunge", "action", "point", 5280, "Teleport yourself and up to five willing allies within 30 ft to a body of water up to 1 mile away (pick a water cell): you all arrive in or beside it. Once per short rest.", "fathomless_plunge", 1,
			{"choices": [["allies", "Take up to five allies within 30 ft"], ["alone", "Go alone"]], "choice_key": "mode", "choice_title": "Fathomless Plunge"})
	# Genie's Vessel: Bottled Respite (Genie 1st), Sanctuary Vessel (10th).
	if f.has("genies_vessel"):
		if not in_vessel(c):
			var vx := {}
			if f.has("sanctuary_vessel"):
				vx = {"choices": [["allies", "Bring up to five allies within 30 ft"], ["alone", "Go in alone"]], "choice_key": "mode", "choice_title": "Bottled Respite: who comes with you?"}
			mk.call("bottled_respite", "Bottled Respite", "action", "self", 0, "Vanish into your genie's vessel for up to %d hours: nothing outside can see, target or reach you%s. Leave with a bonus action (you come out where you went in). Once per long rest." % [2 * pb, ", or the up to five allies you bring (Sanctuary Vessel)" if f.has("sanctuary_vessel") else ""], "genies_vessel", 1, vx)
		elif vessel_of(c) == str(c.id) and f.has("sanctuary_vessel"):
			mk.call("vessel_rest", "Rest in the Vessel", "long", "self", 0, "Ten minutes inside (not in a fight): everyone in the vessel gets the benefits of a short rest, and adds %d to the hit points regained from the first Hit Dice they spend (Sanctuary Vessel)." % pb)
			gate.call(not s.in_combat, "Not in a fight")
	if in_vessel(c):
		mk.call("leave_vessel", "Leave the Vessel", "bonus", "self", 0, "Step back out of the genie's vessel%s." % (": everyone inside comes out with you" if vessel_of(c) == str(c.id) else ""))
	# Leftovers from the fighter audit: Know Your Enemy (Battle Master 7th), Echo Avatar (Echo Knight 7th).
	if f.has("know_your_enemy"):
		mk.call("know_your_enemy", "Know Your Enemy", "long", "creature", 120, "Study a creature you can see for a minute (not in a fight): learn whether it is your equal, superior or inferior in two traits you pick.", "", 1,
			{"choices": KYE_TRAITS, "choice_key": "trait1", "choice_title": "Know Your Enemy: first trait",
			 "choices2": KYE_TRAITS, "choice_key2": "trait2", "choice_title2": "Know Your Enemy: second trait"})
		gate.call(not s.in_combat, "Takes a minute of study: not in a fight")
	if f.has("echo_avatar"):
		if has_tag(c, "echo_avatar"):
			mk.call("end_echo_avatar", "End Echo Avatar", "free", "self", 0, "Your mind returns to your own body.")
		elif not echoes_of(c).is_empty():
			mk.call("echo_avatar", "Echo Avatar", "action", "self", 0, "For up to 10 minutes see and hear through your echo instead of your own eyes and ears (you are blinded and deafened meanwhile). It can roam up to 1,000 ft from you without fading.")
	return []

## Checks before anything is spent for the 2026-12 warlock actions ("" = fine).
func _warlock_ok(c: Dictionary, a: Dictionary, t: Dictionary, cellp: Vector2i, opts: Dictionary) -> String:
	match a.id:
		"dark_delirium":
			if t.is_empty() or not alive(t) or t.id == c.id or int(t.hp) <= 0:
				return "Pick a creature within 60 ft."
			if not can_see(c, t):
				return "You must see the creature."
		"create_thrall":
			if t.is_empty() or not alive(t) or t.id == c.id or int(t.hp) <= 0:
				return "Touch a creature."
			if str(t.get("type", "")) != "humanoid":
				return "Create Thrall only works on a humanoid."
			if not is_incapacitated(t):
				return "%s must be incapacitated first." % str(t.name)
		"limited_wish":
			var sid := str(opts.get("spell", ""))
			if not limited_wish_choices().any(func(r): return str(r[0]) == sid):
				return "Pick a spell of 6th level or lower with a casting time of 1 action."
			if res_left(c, "limited_wish") <= 0:
				return "Limited Wish isn't ready yet."
		"fathomless_plunge":
			if not in_bounds(cellp) or cell(cellp) != WATER:
				return "Pick a cell of water (a lake, a river or the sea)."
		"eldritch_master", "vessel_rest":
			if s.in_combat:
				return "Not in a fight."
		"know_your_enemy":
			if s.in_combat:
				return "Not in a fight."
			if t.is_empty() or t.id == c.id or not alive(t):
				return "Pick a creature to study."
			if not can_see(c, t):
				return "You must be able to see it."
		"echo_avatar":
			if echoes_of(c).is_empty():
				return "You need an echo."
	return ""

## Runs the 2026-12 warlock actions (costs already paid). False when `a` isn't one of them.
func _warlock_feature(c: Dictionary, a: Dictionary, t: Dictionary, targets: Array, cellp: Vector2i, opts: Dictionary) -> bool:
	match a.id:
		"eldritch_master":
			c.pact_used = 0
			log_line("%s pleads with their patron for a minute, and the pact's power floods back (Eldritch Master: every Pact Magic slot regained)." % nm(c))
			fx("burst", c.pos, c.pos, "#b38cff", [], "buff")
			return true
		"dark_delirium":
			var mode := "frightened" if str(opts.get("mode", "charmed")) == "frightened" else "charmed"
			log_line("%s weaves a fey dream around %s (Dark Delirium)." % [nm(c), nm(t)])
			if saving_throw(t, "wis", _warlock_dc(c), c, {"magic": true, "cond": mode}):
				log_line("  %s shakes off the illusion." % nm(t))
				return true
			start_concentration(c, "dark_delirium", "Dark Delirium")
			var de: Dictionary = add_effect(t, {"name": "Dark Delirium (%s)" % mode, "cond": mode, "delirium": true, "spell": "dark_delirium", "conc": true,
				"src": c.id, "rounds": 10, "tick_cid": c.id, "end_on_damage": true})
			if de.is_empty():
				end_concentration(c, true)
			else:
				log_line("  %s is lost in a misty realm for up to a minute: it perceives only itself and %s, and can't harm anyone else." % [nm(t), nm(c)])
			return true
		"create_thrall":
			for o in all_combatants():
				for e in o.get("effects", []).duplicate():
					if e.get("thrall", false) and str(e.get("src", "")) == str(c.id):
						o.effects.erase(e)
						log_line("  %s is no longer %s's thrall." % [nm(o), nm(c)])
			var te: Dictionary = add_effect(t, {"name": "Thrall of %s" % str(c.name), "cond": "charmed", "tag": "pacified", "thrall": true, "curse": true,
				"src": c.id, "rounds": 999999, "tick_cid": "none"})
			if not te.is_empty():
				log_line("%s lays a hand on %s and binds its mind (Create Thrall): it is charmed until Remove Curse is cast on it, and won't harm %s or their allies." % [nm(c), nm(t), nm(c)])
				fx("burst", t.pos, t.pos, "#b38cff", [], "buff")
			return true
		"limited_wish":
			c.wish_spell = str(opts.get("spell", ""))
			log_line("%s speaks a wish: %s is theirs to cast once, with its action, no slot and no components (Limited Wish)." % [nm(c), str(Data.spell(c.wish_spell).get("name", c.wish_spell))])
			return true
		"fathomless_plunge":
			var party: Array = [c]
			if str(opts.get("mode", "allies")) != "alone":
				var near: Array = allies_of(c, false).filter(func(o): return int(o.hp) > 0 and o.has("pos") and not is_incapacitated(o) and dist(c, o) <= 30 and not o.get("echo", false) and not in_rope(o))
				near.sort_custom(func(x, y): return dist(c, x) < dist(c, y))
				party.append_array(near.slice(0, 5))
			log_line("%s calls on the depths and %s into dark water (Fathomless Plunge)." % [nm(c), "plunges" if party.size() == 1 else "the group plunge"])
			for o in party:
				var spot: Vector2i = _free_spot_near(cellp, maxi(1, int(sqrt(occupied_cells(o).size()))))
				if spot.x < 0 or not teleport(o, spot):
					log_line("  There is no room for %s there." % nm(o))
			return true
		"bottled_respite":
			var who: Array = [c]
			if c.features.has("sanctuary_vessel") and str(opts.get("mode", "allies")) == "allies":
				var near2: Array = allies_of(c, false).filter(func(o): return int(o.hp) > 0 and o.has("pos") and not is_incapacitated(o) and dist(c, o) <= 30 and not o.get("echo", false) and not in_vessel(o) and not in_rope(o))
				near2.sort_custom(func(x, y): return dist(c, x) < dist(c, y))
				who.append_array(near2.slice(0, 5))
			var hrs: int = 2 * int(c.prof)
			for o in who:
				o.hidden = false
				add_effect(o, {"name": "Inside %s's vessel" % str(c.name), "tag": "in_vessel", "pocket": "vessel:" + str(c.id), "src": c.id, "rounds": hrs * 600, "tick_cid": c.id})
			fx("burst", c.pos, c.pos, "#7fd6ff", [], "buff")
			if who.size() == 1:
				log_line("%s vanishes into their genie's vessel (Bottled Respite, up to %d hours)." % [nm(c), hrs])
			else:
				log_line("%s vanishes into their genie's vessel, drawing in %s (Sanctuary Vessel, up to %d hours)." % [nm(c), ", ".join(who.slice(1).map(func(o): return str(o.name))), hrs])
			return true
		"leave_vessel":
			if vessel_of(c) == str(c.id):
				_empty_vessel(str(c.id), "%s steps out of the vessel%s." % [nm(c), ", and everyone inside comes too" if all_combatants().filter(func(o): return vessel_of(o) == str(c.id)).size() > 1 else ""])
			else:
				remove_effects_where(c, func(e): return e.get("tag", "") == "in_vessel")
				log_line("%s steps out of the genie's vessel." % nm(c))
			return true
		"vessel_rest":
			pass_time(100)
			var ids: Array = all_combatants().filter(func(o): return vessel_of(o) == str(c.id) and alive(o) and int(o.hp) > 0).map(func(o): return str(o.id))
			var resters: String = nm(c)
			if ids.size() > 1:
				resters = "%s and %d other%s" % [nm(c), ids.size() - 1, "" if ids.size() == 2 else "s"]
			log_line("%s rest%s ten minutes in the vessel's luxurious interior (Sanctuary Vessel)." % [resters, "s" if ids.size() <= 1 else ""])
			_finish_short_rest(ids)
			for id in ids:
				C(id).vessel_hd = int(c.prof)
			return true
		"know_your_enemy":
			var keys: Array = [str(opts.get("trait1", "ac")), str(opts.get("trait2", "hp"))]
			if keys[0] == keys[1]:
				keys.resize(1)
			var parts: PackedStringArray = []
			for k in keys:
				var label: String = k
				for row in KYE_TRAITS:
					if row[0] == k:
						label = str(row[1])
				var mine: int = _kye_value(c, k)
				var theirs: int = _kye_value(t, k)
				parts.append("%s: %s yours" % [label, "equal to" if theirs == mine else ("superior to" if theirs > mine else "inferior to")])
			log_line("%s studies %s for a minute (Know Your Enemy). %s." % [nm(c), nm(t), "; ".join(parts)])
			return true
		"echo_avatar":
			for cond in ["blinded", "deafened"]:
				add_effect(c, {"name": "Echo Avatar (%s)" % cond, "cond": cond, "tag": "echo_avatar", "src": c.id, "rounds": 100, "tick_cid": c.id})
			log_line("%s's mind slips into their echo: they see and hear through it, blind and deaf in their own body (Echo Avatar)." % nm(c))
			return true
		"end_echo_avatar":
			remove_effects_where(c, func(e): return e.get("tag", "") == "echo_avatar")
			log_line("%s's mind returns to their own body." % nm(c))
			return true
	return false

## Know Your Enemy: `o`'s value for trait `k` (see KYE_TRAITS).
func _kye_value(o: Dictionary, k: String) -> int:
	match k:
		"ac":
			return eff_ac(o)
		"hp":
			return int(o.get("hp", 0))
		"levels":
			var n := 0
			for x in o.get("class_levels", {}):
				n += int(o.class_levels[x])
			return n
		"fighter":
			return int(o.get("class_levels", {}).get("fighter", 0))
	return int(o.get("scores", {}).get(k, 10))

## Everyone inside the genie's vessel of warlock `wid` comes out.
func _empty_vessel(wid: String, line: String) -> void:
	for o in all_combatants():
		remove_effects_where(o, func(e): return e.get("tag", "") == "in_vessel" and str(e.get("src", "")) == wid)
	if line != "":
		log_line(line)

## The vessel spills its occupants when its warlock drops or dies.
func _vessel_check() -> void:
	var done := {}
	for o in all_combatants():
		var wid: String = vessel_of(o)
		if wid == "" or done.has(wid):
			continue
		var w: Dictionary = C(wid)
		if w.is_empty() or not alive(w) or int(w.hp) <= 0 or w.get("death", {}).get("dead", false):
			done[wid] = true
			_empty_vessel(wid, "The genie's vessel spills out everyone inside.")

## Accursed Specter (Hexblade 6th), once per long rest: a humanoid the warlock slays rises as a specter that serves
## it until the warlock's next long rest, with temporary hit points of half the warlock level and the warlock's
## Charisma modifier (at least 0) added to its attack rolls. It rolls its own initiative.
func _accursed_specter(c: Dictionary, t: Dictionary) -> void:
	if not t.get("dead", false) or str(t.get("type", "")) != "humanoid" or t.get("vanishes", false) or t.get("raised", false) or t.get("echo", false) or not t.has("pos"):
		return
	if not fix_ready(c, "accursed_specter") or Data.monster("specter").is_empty():
		return
	if not fix_use(c, "accursed_specter", true, "%s falls to %s. Accursed Specter: raise its spirit as a specter that serves you until your next long rest?" % [t.name, c.name]):
		return
	var o: Dictionary = summon_creature(c, "specter", t.pos, {"name": "Accursed Specter", "own_init": true, "dismissable": false})
	if o.is_empty():
		return
	spend_res(c, "accursed_specter")
	t.raised = true
	o.accursed = str(c.id)
	o.temp_hp = maxi(int(o.get("temp_hp", 0)), int(c.class_levels.get("warlock", 6)) / 2)
	var cb: int = maxi(0, int(c.mods.get("cha", 0)))
	for atk in o.get("attacks", []):
		if atk.has("to_hit"):
			atk.to_hit = int(atk.to_hit) + cb
	o.summary = "Specter raised from %s, serving %s until their next long rest" % [str(t.name), str(c.name)]
	enter_initiative(c, [o])
	fx("burst", o.pos, o.pos, "#9fa8c8", [], "buff")
	log_line("  [color=#9fa8c8]%s's spirit tears free of its body as a specter bound to %s (Accursed Specter).[/color]" % [nm(t), nm(c)])


# ================================================================ readied actions (the Ready action, PHB p.193)
# On its turn a creature picks a trigger it can perceive and an attack or a spell to answer it with. Until the
# start of its next turn, when the trigger happens it can use its reaction: one weapon attack (Extra Attack is for
# the Attack action on your own turn), or the spell it cast earlier and held. A held spell spends its slot when it
# is readied and needs concentration until it is released: if the concentration breaks, the spell is lost.
# The record is an effect with tag "readied" on the creature (it ends at the start of its next turn by itself):
#   with:  the action answering the trigger ("atk:..." a weapon attack, "sp:..." a spell)
#   label: what it is, for messages; range: how far it reaches (feet); slot / spell: a held spell
#   when:  "sees" (an enemy it can see comes within range), "who" (that one creature, e.who, does), or
#          "door" (door object e.door opens: then the creature that opened it, or the first enemy seen after)
# A player's character is asked before it fires (ask-first ability "readied"), since ignoring the trigger is
# allowed; monsters and AI-played characters always take the shot.

## The Ready action for `c`, built from the attacks and spells already in `out`: choices = what to ready,
## choices2 = the trigger. Taken with opts {ready_with, ready_when}.
func _ready_action(c: Dictionary, out: Array) -> Dictionary:
	var a := _act("ready", "Ready", "basic", "action", "self", 0,
		"Hold an attack or a spell until something you choose happens (an enemy comes into view or range, a door opens). " +
		"Until the start of your next turn, when it does you use your reaction: one weapon attack, or the spell. " +
		"A readied spell spends its slot now and needs concentration until it is released. Hiding while you wait keeps you hidden.",
		{"cat": "basic", "choice_key": "ready_with", "choice_title": "Ready what?", "choice_key2": "ready_when", "choice_title2": "When does it go off?"})
	if not s.in_combat:
		a.enabled = false
		a.reason = "Only in a fight (it waits for your next turn)"
		return a
	if not is_turn_of(c):
		return a   # can't be taken anyway; the lists are built on its own turn
	var info := {}
	var picks: Array = []
	for w in out:
		if not w.get("enabled", true):
			continue
		if w.kind == "weapon" and str(w.cost) == "attack" and not w.get("from_echo", false):
			var atk: Dictionary = w.atk
			var melee: bool = atk.get("melee", true)
			var rng: int = int(atk.get("reach", 5)) if melee else (int(atk.get("range", 0)) if int(atk.get("range", 0)) > 0 else int(atk.get("long_range", 0)))
			if rng <= 0:
				continue
			var lbl: String = "Attack: %s (%s %d ft)" % [str(w.name), "reach" if melee else "range", rng]
			info[str(w.id)] = {"label": "attack with %s" % str(w.name), "range": rng, "slot": 0, "spell": ""}
			picks.append([str(w.id), lbl])
		elif str(w.id) == "magic_stone_throw" and not info.has("magic_stone_throw"):
			# A held magic stone: the spell was cast earlier, so readying a throw needs no slot or concentration.
			var mrng: int = int(w.atk.get("range", 60))
			info["magic_stone_throw"] = {"label": "throw a magic stone", "range": mrng, "slot": 0, "spell": ""}
			picks.append(["magic_stone_throw", "Throw: Magic Stone (range %d ft, a stone is used only when it goes off)" % mrng])
		elif w.kind == "spell" and _readiable_spell(c, w):
			var lv: int = int(w.slots[0])
			var rng2: int = int(w.range)
			var conc_now: String = str(c.get("conc", {}).get("name", "")) if c.get("conc", null) is Dictionary else ""
			var lbl2: String = "Cast: %s (range %d ft%s, held with concentration%s)" % [str(w.name), rng2,
				", level %d slot spent now" % lv if lv > 0 else "", ": ends %s" % conc_now if conc_now != "" else ""]
			info[str(w.id)] = {"label": str(Data.spell(str(w.spell)).get("name", w.name)), "range": rng2, "slot": lv, "spell": str(w.spell)}
			picks.append([str(w.id), lbl2])
	a.choices = picks
	a.ready_info = info
	if picks.is_empty():
		a.enabled = false
		a.reason = "No attack or spell to ready"
		return a
	var whens: Array = [["sees", "An enemy you can see comes within range (steps into view, rounds a corner, comes through a door)"]]
	for d in MapObjects.list(s):
		if not MapObjects.is_door(d) or d.get("open", false) or MapObjects.hidden(d) or not d.has("id"):
			continue
		var ft: int = cheb(c.pos, d.pos) * 5
		if ft > 120:
			continue
		whens.append(["door:" + str(d.id), "The %s %d ft %s opens: shoot whoever opened it (or the first enemy to show)" % [MapObjects.name_of(d).to_lower(), ft, _compass(c.pos, d.pos)]])
	for o in all_combatants():
		if o.id == c.id or not alive(o) or int(o.hp) <= 0 or not hostile(c, o) or not same_space(c, o) or not los(c, o) or not can_see(c, o) or dist(c, o) > 240:
			continue
		whens.append(["who:" + str(o.id), "%s comes within range" % str(o.name)])
	a.choices2 = whens
	return a

## Spell handlers that need more than "this creature" (a destination, a word, extra points, a weapon swing, a summon).
const READY_NO_SPECIALS := ["tasha_spirit", "conjure", "polymorph", "summon", "summon_beast", "raise_undead", "misty_step", "thunder_step",
	"dimension_door", "spiritual_weapon", "animate_objects", "delayed_blast_fireball", "meteor_swarm", "vortex_warp", "command",
	"booming_blade", "green_flame_blade", "true_strike", "eyebite", "gravity_fissure"]

## A spell that can be readied against a creature that sets off the trigger: cast with an action, aimed at a
## creature or a point, harmful, paid with a slot (or a cantrip), not something that needs other choices.
func _readiable_spell(c: Dictionary, w: Dictionary) -> bool:
	var sp: Dictionary = Data.spell(str(w.get("spell", "")))
	if sp.is_empty() or str(sp.get("casting_time", "")) != "action" or not str(w.target) in ["enemy", "creature", "point"]:
		return false
	if w.get("slots", []).is_empty() or str(w.get("item_uid", "")) != "" or w.get("psi", false) or int(w.get("ki_cost", 0)) > 0 \
			or int(w.get("ritual", 0)) > 0 or w.get("innate", false) or w.get("choices", []).size() > 0 or str(w.id).get_slice(":", 0) != "sp":
		return false
	var cb = sp.get("combat", null)
	if not cb is Dictionary or str(cb.get("special", "")) in READY_NO_SPECIALS:
		return false
	var harmful: bool = cb.get("save", null) != null or cb.has("damage") or cb.get("attack", null) != null or int(cb.get("darts", 0)) > 0
	if not harmful:
		return false
	var lv: int = int(w.slots[0])
	return lv == 0 or slots_free(c, lv) > 0

## "north", "south-east"... from cell `a` toward cell `b`.
func _compass(a: Vector2i, b: Vector2i) -> String:
	var d: Vector2i = b - a
	var ns: String = "north" if d.y < 0 else ("south" if d.y > 0 else "")
	var ew: String = "west" if d.x < 0 else ("east" if d.x > 0 else "")
	if absi(d.y) * 2 < absi(d.x):
		ns = ""
	if absi(d.x) * 2 < absi(d.y):
		ew = ""
	if ns != "" and ew != "":
		return ns + "-" + ew
	return ns + ew if ns + ew != "" else "here"

## Take the Ready action: opts.ready_with (one of a.choices) and opts.ready_when (one of a.choices2).
func _take_ready(c: Dictionary, a: Dictionary, params: Dictionary) -> bool:
	var opts: Dictionary = params.get("opts", {})
	var with: String = str(opts.get("ready_with", ""))
	var when: String = str(opts.get("ready_when", ""))
	var info: Dictionary = a.get("ready_info", {})
	if not info.has(with) or not a.get("choices2", []).any(func(x): return str(x[0]) == when):
		log_line("[color=#888]%s: pick what to ready and when it goes off.[/color]" % c.name)
		return false
	var inf: Dictionary = info[with]
	var lv: int = int(inf.slot)
	if lv > 0 and slots_free(c, lv) <= 0:
		log_line("[color=#888]%s has no level %d slot left to hold %s.[/color]" % [c.name, lv, str(inf.label)])
		return false
	pay(c, "action")
	# One readied action at a time (a second Ready, after Action Surge, replaces the first).
	for old in c.effects.duplicate():
		if old.get("tag", "") == "readied":
			_drop_readied(c, old)
	var e := {"eid": new_id("e"), "name": "Readied: %s" % str(inf.label), "tag": "readied", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start",
		"with": with, "label": str(inf.label), "range": int(inf.range), "slot": lv, "mods": {}}
	var trig: String = "an enemy comes within range"
	if when.begins_with("who:"):
		e.when = "who"
		e.who = when.get_slice(":", 1)
		trig = "%s comes within range" % str(C(str(e.who)).get("name", "that creature"))
	elif when.begins_with("door:"):
		e.when = "door"
		e.door = when.get_slice(":", 1)
		trig = "the door opens"
	else:
		e.when = "sees"
	if str(inf.spell) != "":
		if lv > 0:
			spend_slot(c, lv)
		e.spell = "readied:" + str(inf.spell)
		e.conc = true
		start_concentration(c, str(e.spell), "a readied %s" % str(inf.label))
	c.effects.append(e)
	log_line("%s readies an action: [b]%s[/b] when %s.%s" % [nm(c), str(inf.label) if str(inf.spell) != "" else str(inf.label).capitalize(), trig,
		" (The spell is cast now and held: %s.)" % ("level %d slot spent, concentrating" % lv if lv > 0 else "concentrating") if str(inf.spell) != "" else ""])
	return true

## Take a readied action away without firing it (and let go of a held spell's concentration, quietly).
func _drop_readied(c: Dictionary, e: Dictionary) -> void:
	c.effects.erase(e)
	if e.get("conc", false) and c.get("conc", null) is Dictionary and str(c.conc.get("spell", "")) == str(e.get("spell", "")):
		c.conc = {}

func _readied_of(c: Dictionary) -> Dictionary:
	for e in c.get("effects", []):
		if e.get("tag", "") == "readied":
			return e
	return {}

## Whether anyone has an action readied (so a move only does the extra work when it matters).
func _any_readied() -> bool:
	for c in all_combatants():
		if not _readied_of(c).is_empty():
			return true
	return false

## Whether readied creature `r` (record `e`) has `t` in its sights: an enemy it can see, within the reach or
## range of what it readied (and the very creature named, for a "who" trigger).
func _ready_sees(r: Dictionary, e: Dictionary, t: Dictionary) -> bool:
	if t.id == r.id or not alive(t) or int(t.hp) <= 0 or not hostile(r, t) or not same_space(r, t):
		return false
	if str(e.get("when", "")) == "who" and str(e.get("who", "")) != str(t.id):
		return false
	if dist(r, t) > int(e.get("range", 5)) or not los(r, t):
		return false
	return can_see(r, t)

## For every creature with a readied action: the enemies it has in its sights right now {rid: {tid: true}}.
## Taken just before something changes, so readied_check can tell who has only just come into view.
func readied_watch() -> Dictionary:
	var out := {}
	for r in all_combatants():
		var e: Dictionary = _readied_of(r)
		if e.is_empty():
			continue
		var seen := {}
		for t in all_combatants():
			if _ready_sees(r, e, t):
				seen[t.id] = true
		out[r.id] = seen
	return out

## Something changed (a creature took a step, a door opened). Readied actions whose trigger just happened go
## off: an enemy newly in sight and in range ("sees" / "who"), or the door that was readied for. `before` is
## readied_watch() from just before the change; `mover` is the creature that caused it (the first choice of
## target); `door` the door that just opened ({} if none).
func readied_check(before: Dictionary, mover: Dictionary = {}, door: Dictionary = {}) -> void:
	if not s.get("in_combat", false):
		return
	for rid in before:
		var r: Dictionary = C(str(rid))
		if r.is_empty() or not alive(r) or int(r.hp) <= 0:
			continue
		var e: Dictionary = _readied_of(r)
		if e.is_empty() or not can_react(r) or is_incapacitated(r):
			continue
		var kind: String = str(e.get("when", "sees"))
		var opened: bool = kind == "door" and not door.is_empty() and str(door.get("id", "")) == str(e.get("door", ""))
		if kind == "door" and not opened:
			continue
		var cands: Array = []
		for t in all_combatants():
			if not _ready_sees(r, e, t):
				continue
			if not opened and (before[rid] as Dictionary).has(t.id):
				continue   # already in its sights: it didn't just come into view
			cands.append(t)
		if cands.is_empty():
			if opened:
				# The door opened but nobody shows yet: the first enemy that comes into view gets it.
				e.when = "sees"
				log_line("  The door opens. %s holds steady, waiting for the first enemy to show." % nm(r))
			continue
		var pick: Dictionary = {}
		if not mover.is_empty() and cands.any(func(q): return q.id == mover.id):
			pick = mover
		else:
			var from: Vector2i = door.pos if opened else r.pos
			var best: int = 1 << 30
			for t in cands:
				var d: int = cheb(from, t.pos)
				if d < best:
					best = d
					pick = t
		_fire_readied(r, e, pick, "opens the door" if opened and not mover.is_empty() and pick.id == mover.id else ("is there as the door opens" if opened else "comes into your sights"))

## Readied creature `r` answers its trigger at `t` (a player's character is asked first; saying no keeps it ready).
func _fire_readied(r: Dictionary, e: Dictionary, t: Dictionary, how: String) -> void:
	if not fix_use(r, "readied", true, "%s %s, %d ft away. Use your readied action (%s) now, with your reaction?" % [str(t.name), how, dist(r, t), str(e.get("label", "action"))]):
		return
	_drop_readied(r, e)
	use_reaction(r)
	log_line("%s's [b]readied action[/b] goes off: %s %s!" % [nm(r), nm(t), how])
	var a: Dictionary = find_action(r, str(e.get("with", "")))
	if a.is_empty():
		log_line("[color=#888]  ...but %s can't do it any more.[/color]" % nm(r))
		return
	if str(e.get("spell", "")) != "":
		var sa: Dictionary = a.duplicate(true)
		sa.slots = [int(e.get("slot", 0))]
		sa.readied = true
		_cast(r, sa, [] if str(sa.target) == "point" else [t], t.pos, {"slot": int(e.get("slot", 0))})
		return
	if str(a.id) == "magic_stone_throw":
		var se: Dictionary = _held_stone(r, str(a.get("eid", "")))
		if se.is_empty():
			log_line("[color=#888]  ...but %s has no magic stone left to throw.[/color]" % nm(r))
			return
		se.uses = int(se.uses) - 1
		if int(se.uses) <= 0:
			remove_effect(r, se.eid)
		var mres: Dictionary = _attack_with(r, t, a.atk, {"opportunity": true})
		MapObjects.after_attack(self, r, a.atk, mres.get("target", t))
		return
	if a.kind != "weapon":
		return
	var piece: Dictionary = Inventory.spend_ammo(r, a)
	if piece.get("none", false):
		log_line("[color=#888]  ...but %s has nothing left to shoot.[/color]" % nm(r))
		return
	var res: Dictionary = _attack_with(r, t, Inventory.boost_attack(r, a.atk), {"opportunity": true})
	Inventory.note_spent(r, piece, res.get("hit", false))
	MapObjects.after_attack(self, r, a.atk, res.get("target", t))

# ================================================================ Glyph of Warding and Symbol (armory chat 3)
# Both are cast out of a fight (an hour, a minute) on a square within 5 ft, and become trap objects (MapObjects
# "glyph" / "symbol") that the caster's side can see and never sets off (o.safe_team: the password they share).
# The caster picks who does set them off (Rules.WARDS: anyone, or sparing or waiting for an alignment). What they
# do when they go off hits everyone in reach, by the book. Simplified: a glyph stays where it was drawn (no
# objects carrying it), the spell glyph (a stored spell) is not offered, and a Symbol's area ignores walls.

const GLYPH_TYPES := ["acid", "cold", "fire", "lightning", "thunder"]
## Symbol's eight effects (PHB p.280): the save, a colour, and what failing does.
const SYMBOLS := {
	"death": {"name": "Death", "save": "con", "color": "#7a5c8a", "text": "10d10 necrotic (half on a save)"},
	"discord": {"name": "Discord", "save": "con", "color": "#c97a3a", "text": "1 minute of bickering: disadvantage on attack rolls and ability checks"},
	"fear": {"name": "Fear", "save": "wis", "color": "#5a5a8a", "text": "frightened for 1 minute"},
	"hopelessness": {"name": "Hopelessness", "save": "cha", "color": "#4a5a6a", "text": "1 minute of despair: no attacks and no harmful spells"},
	"insanity": {"name": "Insanity", "save": "int", "color": "#8a3a7a", "text": "insane for 1 minute: incapacitated"},
	"pain": {"name": "Pain", "save": "con", "color": "#b03a2e", "text": "incapacitated with pain for 1 minute"},
	"sleep": {"name": "Sleep", "save": "wis", "color": "#4a6a9a", "text": "unconscious for 10 minutes, until hurt"},
	"stunning": {"name": "Stunning", "save": "wis", "color": "#c9a14a", "text": "stunned for 1 minute"},
}
const SYMBOL_ROUNDS := 100   # 10 minutes
const SYMBOL_REACH := 12     # 60 ft, in squares

## Where a glyph may be drawn: a square in bounds that isn't wall and holds no other trap. "" if fine.
func glyph_spot_problem(at: Vector2i) -> String:
	if not in_bounds(at) or cell(at) == WALL:
		return "There's no surface there to draw it on."
	for o in MapObjects.list(s):
		if o.pos == at and MapObjects.is_trap(o):
			return "Something is already set on that square."
	return ""

func _glyph_common(c: Dictionary, tid: String, ctx: Dictionary) -> Dictionary:
	var at: Vector2i = ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos
	var why := glyph_spot_problem(at)
	if why != "":
		log_line("  %s" % why)
		return {}
	var o := MapObjects.make_trap(tid, at)
	o.any = true
	o.safe_team = str(c.get("team", "party"))
	o.found = str(c.get("team", "")) == "party"   # the players see their own glyph; nobody else does
	o.by = str(c.id)
	o.dc = clampi(int(ctx.get("dc", 13)), 1, 30)
	var ward := str(ctx.get("opts", {}).get("ward", ""))
	o.ward = ward if Rules.ward_ok(ward) else ""
	return o

func _sp_glyph(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var o := _glyph_common(c, "glyph", ctx)
	if o.is_empty():
		return true
	var dt := str(ctx.get("opts", {}).get("dtype", "thunder"))
	o.dtype = dt if dt in GLYPH_TYPES else "thunder"
	o.dmg = "%dd8" % (5 + int(ctx.get("upl", 0)))   # +1d8 for each slot level above 3rd
	o.name = "Glyph of Warding (%s)" % o.dtype
	MapObjects.place(self, o)
	log_line("  %s traces a glyph of warding into the ground: %s %s, DC %d Dexterity save for half. %s." % [nm(c), o.dmg, o.dtype, int(o.dc), Rules.ward_name(str(o.ward))])
	return true

func _sp_symbol(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var o := _glyph_common(c, "symbol", ctx)
	if o.is_empty():
		return true
	var kind := str(ctx.get("opts", {}).get("symbol", "fear"))
	if not SYMBOLS.has(kind):
		kind = "fear"
	o.symbol = kind
	o.save = str(SYMBOLS[kind].save)
	o.name = "Symbol (%s)" % str(SYMBOLS[kind].name)
	MapObjects.place(self, o)
	log_line("  %s inscribes a symbol of %s: %s, DC %d %s save. %s." % [nm(c), kind, str(SYMBOLS[kind].text), int(o.dc), str(o.save).to_upper(), Rules.ward_name(str(o.ward))])
	return true

## Armory chat 26 (Digging): Mold Earth, Move Earth, Stone Shape, Transmute Rock, Shape Water and Passwall.
func _sp_earthwork(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	MapObjects.DIG.cast(self, c, str(sp.get("id", "")), ctx)
	return true

## Armory chat 28 (Strongholds): Mighty Fortress raises a stone fortress for 7 days (permanent after a year of castings).
func _sp_mighty_fortress(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	var p: Vector2i = ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos
	MapObjects.HOLD.cast_mighty(self, c, p)
	return true

## Armory chat 27 (Building): Wall of Stone, a row of stone that sets for good after 10 minutes of concentration.
func _sp_stone_wall(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	MapObjects.BLD.cast_stone_wall(self, c, ctx)
	return true

## Armory chat 5 (Hauling): Tenser's Floating Disk, Alarm and Leomund's Tiny Hut.
func _sp_floating_disk(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	Hauling.cast_disk(self, c, ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos)
	return true

func _sp_alarm(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	Hauling.cast_alarm(self, c, ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos)
	return true

func _sp_tiny_hut(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	Hauling.cast_hut(self, c)
	return true

## Create Food and Water: the party within 30 ft eats and drinks for the day, and the rest of the water fills
## their waterskins (GameCalendar.FOOD).
func _sp_create_food_water(c: Dictionary, sp: Dictionary, cbd: Dictionary, targets: Array, ctx: Dictionary) -> bool:
	GameCalendar.FOOD.create_food_water(self, c)
	return true

## Symbol trap `o` goes off (MapObjects.spring): 60 ft of its effect for 10 minutes. Everyone in it now is targeted,
## and the zone catches anyone who enters it or ends a turn there.
func symbol_activate(o: Dictionary, by: Dictionary) -> void:
	var kind := str(o.get("symbol", "fear"))
	var info: Dictionary = SYMBOLS.get(kind, SYMBOLS.fear)
	var cells: Array = []
	for dx in range(-SYMBOL_REACH, SYMBOL_REACH + 1):
		for dy in range(-SYMBOL_REACH, SYMBOL_REACH + 1):
			var q: Vector2i = o.pos + Vector2i(dx, dy)
			if in_bounds(q) and cell(q) != WALL:
				cells.append(q)
	fx("burst", o.pos, o.pos, str(info.color), cells, "")
	log_line("[color=#c9a0ff]  The symbol of %s blazes: 60 ft around it are caught for 10 minutes (%s, DC %d %s save).[/color]" % [kind, str(info.text), int(o.get("dc", 15)), str(info.save).to_upper()])
	var z := {"zid": new_id("z"), "src": str(o.get("by", "")), "spell": "symbol", "name": "Symbol (%s)" % str(info.name), "cells": cells,
		"data": {"trigger": "end_turn", "symbol": kind, "save": str(info.save)}, "dc": int(o.get("dc", 15)), "upl": 0, "conc": false,
		"rounds": SYMBOL_ROUNDS, "color": str(info.color), "center": o.pos, "area": {"shape": "sphere", "size": 60, "at": "square"}}
	s.zones.append(z)
	var src: Dictionary = C(str(o.get("by", "")))
	for t in all_combatants():
		if alive(t) and t.has("pos") and _in_zone(z, t, t.pos) and _zone_once(z, t):
			_symbol_hit(src, t, kind, int(z.dc))

## One creature caught by a Symbol of `kind`: its save, and what failing does. A creature still under that
## symbol's effect isn't targeted again.
func _symbol_hit(src: Dictionary, t: Dictionary, kind: String, dc: int) -> void:
	if not alive(t) or (int(t.get("hp", 0)) <= 0 and str(t.get("kind", "")) != "pc"):
		return
	var tag := "symbol_" + kind
	if t.get("effects", []).any(func(e): return str(e.get("tag", "")) == tag):
		return
	var info: Dictionary = SYMBOLS.get(kind, SYMBOLS.fear)
	var cond: String = {"fear": "frightened", "insanity": "incapacitated", "pain": "incapacitated", "sleep": "unconscious", "stunning": "stunned"}.get(kind, "")
	var ok: bool = saving_throw(t, str(info.save), dc, src, {"spell": true, "cond": cond, "dmg_type": "necrotic" if kind == "death" else ""})
	if kind == "death":
		var amt: int = Dice.roll("10d10").total
		apply_damage(t, [{"amount": amt / 2 if ok else amt, "type": "necrotic"}], src, {"spell": true})
		return
	if ok:
		return
	var e := {"name": "Symbol of %s" % str(info.name), "tag": tag, "src": "", "spell": "symbol", "rounds": 10, "tick_cid": t.id, "tick_on": "start"}
	match kind:
		"discord":
			e.mods = {"disadvantage_attack": true, "check_dis": ["str", "dex", "con", "int", "wis", "cha"]}
		"hopelessness":
			e.mods = {"hopeless": true}
		"sleep":
			e.cond = cond
			e.rounds = SYMBOL_ROUNDS
			e.end_on_damage = true
		_:
			e.cond = cond
	if not add_effect(t, e).is_empty():
		log_line("  %s: %s." % [nm(t), str(info.text)])
