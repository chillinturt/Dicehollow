# Dicehollow data schema

All rules data lives in `res://data/*.json`. Every file is a JSON **array** of objects.
The loader (`autoload/data.gd`) loads every file matching `spells*.json` into one spell table and
every file matching `monsters*.json` into one monster table, keyed by `id`.

Conventions
- `id`: lowercase snake_case, ASCII only, unique (e.g. `tashas_caustic_brew`, `melfs_acid_arrow`).
- Distances are in **feet** (integers). Grid squares are 5 ft. Touch = 5. Self = 0.
- Durations are in **rounds** (1 round = 6 s): 1 minute = 10, 10 minutes = 100, 1 hour = 600, 8 hours = 4800. 0 = instantaneous.
- Abilities: `str dex con int wis cha`.
- Damage types: `acid bludgeoning cold fire force lightning necrotic piercing poison psychic radiant slashing thunder`.
- Conditions: `blinded charmed deafened frightened grappled incapacitated invisible paralyzed petrified poisoned prone restrained stunned unconscious`.
- Dice strings: `"2d6"`, `"1d8+3"`, `"3"` (flat). No other syntax.
- Summaries/descriptions are short and **in your own words** — never paste book text.

---------------------------------------------------------------------------------------------------
## spells*.json

```jsonc
{
  "id": "fire_bolt",
  "name": "Fire Bolt",
  "level": 0,                        // 0 = cantrip
  "school": "evocation",
  "classes": ["artificer", "sorcerer", "wizard"],   // 2014 class lists INCLUDING XGtE/TCoE expanded lists
  "source": "PHB",                   // PHB, XGtE, TCoE, SCAG, EGtW, FTD, AI, SCC ...
  "casting_time": "action",          // action | bonus | reaction | minute | hour
  "range": 120,                      // feet; 0 = self; 5 = touch
  "components": "V,S",               // V,S,M
  "concentration": false,
  "ritual": false,
  "duration_rounds": 0,
  "summary": "Hurl a mote of fire: ranged spell attack for 1d10 fire. Damage grows at 5th, 11th, 17th level.",
  "cost_gp": 10,                     // optional: gold pieces of materials the spell uses up (Find Familiar). Paid from the
                                     // caster's purse on casting; a creature with no purse (a monster) and a scroll pay nothing
  "combat": { ... }                  // null when the spell has no in-combat automation (utility spells)
}
```

### `combat` object (all keys optional except `target`)

```jsonc
{
  "target": "enemy",        // enemy | ally | creature | self | point | self_area
                            //   enemy/ally/creature: pick creatures within range
                            //   point: pick a cell within range; `area` is centred there (or aimed from caster for cone/line)
                            //   self_area: area originates at the caster (cone/line/cube aimed at a cell, or emanation around caster)
  "max_targets": 1,         // creatures that can be picked (Bless 3, Magic Missile 3 darts -> use darts instead)
  "targets_per_slot": 0,    // extra creatures per slot level above the spell's level (Bless, Hold Person = 1)
  "area": {"shape": "sphere", "size": 20},   // sphere(radius) | cube(side) | cone(length) | line(length) | emanation(radius around caster)
  "attack": "ranged",       // ranged | melee | null  -> spell attack roll vs AC
  "save": "dex",            // ability for the saving throw, or null
  "half_on_save": true,
  "damage": [{"dice": "8d6", "type": "fire"}],   // one or more parts
  "upcast_dice": "1d6",     // added to the FIRST damage part per slot level above base
  "cantrip_scaling": true,  // damage dice count x2 at char level 5, x3 at 11, x4 at 17
  "add_mod": false,         // add the caster's spellcasting modifier to damage (or to healing)
  "rays": 1,                // separate attack rolls (Scorching Ray 3)
  "rays_per_slot": 0,       // extra rays per slot level above base (Scorching Ray 1)
  "beams_scale": false,     // Eldritch Blast: beams 1/2/3/4 at char level 1/5/11/17
  "darts": 0,               // Magic Missile: auto-hit darts (3), +1 per slot above base via darts_per_slot
  "darts_per_slot": 0,
  "heal": "1d8",            // healing dice
  "upcast_heal": "1d8",
  "temp_hp": "1d4+4",
  "upcast_temp_hp": "5",
  "effect": {               // applied: on hit (attack), on failed save (save), or always (no attack/no save, e.g. buffs)
    "name": "Blessed",
    "condition": "paralyzed",          // optional standard condition applied while the effect lasts
    "mods": {                          // all optional
      "ac": 2,                         // flat AC change
      "attack_dice": "1d4",            // added to target's attack rolls
      "save_dice": "1d4",              // added to target's saving throws
      "attack_penalty_dice": "1d4",    // subtracted (Bane)
      "save_penalty_dice": "1d4",
      "speed": -10,                    // flat speed change in feet
      "speed_mult": 0.5,               // multiply speed (0 = can't move)
      "advantage_attack": true,        // target has advantage on its attacks
      "disadvantage_attack": true,     // target has disadvantage on its attacks
      "grants_advantage": true,        // attacks AGAINST target have advantage
      "grants_disadvantage": true,     // attacks AGAINST target have disadvantage
      "resist": ["fire"],              // damage resistances gained
      "extra_damage": {"dice": "1d6", "type": "radiant"},  // target's weapon hits deal extra damage
      "no_reactions": true,
      "no_heal": true,
      "vulnerable_to_caster": {"dice": "1d6", "type": "necrotic"},  // caster deals extra dmg to this target (Hunter's Mark: weapon hits; Hex: any attack; others e.g. Bestow Curse: attacks and spells)
      "min_ac": 16,                    // AC can't be lower than this (Barkskin)
      "fly": 60,                       // flying speed (Fly)
      "save_adv": ["wis"],             // advantage on these saving throws (Beacon of Hope)
      "save_adv_spell": true,          // advantage on saves against spells (Circle of Power)
      "max_heal": true,                // healing spells on the target heal the maximum (Beacon of Hope)
      "cond_immune": ["restrained"],   // immune to these conditions (Freedom of Movement)
      "grants_disadvantage_vs": ["fiend"],  // attacks against the target from these creature types have disadvantage
      "half_str_damage": true,         // target deals half damage with Strength weapon attacks (Ray of Enfeeblement)
      "death_ward": true               // the first drop to 0 HP leaves the target at 1 instead (Death Ward)
    },
    "one_attack": true,                // ends after the next attack roll against the target (Guiding Bolt)
    "one_save": true,                  // ends after the target's next saving throw (Mind Sliver)
    "escape": ["str"],                 // a restraint the target can end with an action: check vs the spell DC (Web)
                                       //   any ability works; STR/DEX use Athletics/Acrobatics (Wrathful Smite: ["wis"])
    "save_ends": true,                 // target repeats the save at the end of each of its turns
    "save_on_damage": true,            // target repeats the save each time it takes damage (Enemies Abound)
    "tag": "sanctuary",                // engine hook: sanctuary, expeditious_retreat, dragons_breath, compelled,
                                       //   enemies_abound, swift_quiver (see below)
    "tick_damage": {                   // damage over time on the target's own turn
      "dice": "4d10", "type": "psychic",
      "when": "end",                   // start | end of the target's turn
      "save": "wis",                   // optional: save first; success ends the spell, failure takes the damage
      "once": false,                   // true = happens once, then the effect ends (Melf's Acid Arrow)
      "upcast": "1d10"                 // added per slot level above the spell's level
    },
    "on_hit": {                        // smites: what happens after the weapon hit's damage
      "save": "str", "push": 10, "condition": "prone",   // on a failed save (Thunderous Smite)
      "escape": ["wis"],                                  // lasting condition ended by a check (Wrathful Smite)
      "tick_damage": { ... }                              // lasting damage (Searing Smite)
    },                                 // a lasting rider keeps the caster's concentration; otherwise the spell ends
    "breath": {"dice": "3d6", "save": "dex", "shape": "cone", "size": 15},  // Dragon's Breath: the target's breath action
    "duration_rounds": 10              // shorter than the spell = runs out without ending concentration
  },
  "half_on_miss": true,     // attack spells: a miss deals half the damage and applies no effect (Melf's Acid Arrow)
  "sustain": {              // repeat the damage on later turns while concentrating (Witch Bolt, Heat Metal)
    "cost": "action",       // action | bonus
    "range": 30,            // spell ends if the target is beyond this or out of sight when you try
    "on_hit": true,         // attack spells: only locks on when the first attack hits
    "ends_on_other_action": true, // spending your action on anything else (after the cast turn) ends the spell (Witch Bolt)
    "upcast": "1d8",        // optional: added per slot level above base
    "reapply_effect": true, // re-applies `effect` (Heat Metal's disadvantage)
    "damage": [{"dice": "1d12", "type": "lightning"}]
  },
  "zones_extra": [ { ... } ],  // more zones on the same cells with other triggers (Hunger of Hadar's end-of-turn acid)
  "zone": {                 // persistent area left on the map (Cloud of Daggers, Moonbeam, Web, Spirit Guardians uses aura)
                            // creatures already inside when it's cast aren't affected until their turn trigger,
                            // so don't add top-level damage/save to a zone spell unless it really hits on casting
    "trigger": "start_turn",           // start_turn: starts its turn inside, or enters it for the first time on a turn
                                       // end_turn: ends its turn inside, or enters it (Create Bonfire)
                                       // move: every 5 ft moved inside it (Spike Growth)
    "enter": true,                     // false = entering doesn't trigger it, only the turn trigger (Stinking Cloud)
    "enemies_only": false,             // spares the caster's side (Guardian of Faith)
    "save": "con", "half_on_save": true,
    "damage": [{"dice": "2d10", "type": "radiant"}],
    "effect": { ... },                 // effect applied on failed save while inside (e.g. restrained)
    "difficult": false                 // zone cells are difficult terrain
  },
  "aura": {                 // moves with the caster (Spirit Guardians). Same keys as zone + "radius", "enemies_only", "allies_only", "include_self" (also affects its source)
    "radius": 15, "enemies_only": true, "trigger": "start_turn",
    "save": "wis", "half_on_save": true, "damage": [{"dice": "3d8", "type": "radiant"}], "speed_mult": 0.5
  },
  "enemies_only": false,    // area hits only creatures hostile to the caster ("each creature of your choice")
  "special": "magic_missile"   // for spells the engine handles with custom code (see list below); other keys still apply
}
```

Special handlers the engine implements (`_sp_<name>` in combat_engine.gd; use these exact strings, otherwise omit `special`):
`magic_missile, toll_the_dead, sleep, color_spray, eldritch_blast, chromatic_orb, misty_step, dimension_door, thunder_step,
thunderwave, booming_blade, green_flame_blade, hunters_mark, hex, spiritual_weapon, vampiric_touch, magic_stone, animate_objects,
tiny_servant, mage_armor, shield, armor_of_agathys, heroism, mirror_image, blur, invisibility, greater_invisibility, haste, slow,
banishment, rope_trick, hold_person, hold_monster, polymorph, power_word_kill, power_word_stun, revivify, spare_the_dying, ray_of_frost,
chill_touch, shocking_grasp, true_strike, resistance, guidance, blade_ward, shillelagh, faerie_fire, healing_word_mass,
lesser_restoration, life_transference, divine_word, power_word_pain, chaos_bolt, lightning_lure, negative_energy_flood,
enlarge_reduce, vortex_warp, calm_emotions, reality_break, prismatic_spray, mass_heal, eyebite, summon_beast,
delayed_blast_fireball, meteor_swarm, gravity_fissure, dispel_magic, command, summon`

`"special": "summon"` brings a creature from the bestiary into play under the caster's player's control (Find
Familiar, Find Steed, Find Greater Steed, Phantom Steed). It reads a `summon` block beside it:

```jsonc
"combat": {
  "target": "point",                 // where it appears (the spell's range applies)
  "special": "summon",
  "summon": {
    "forms": ["owl", "cat", "bat"],  // monster ids the caster picks from (ones missing from the bestiary are left out)
    "spirit": ["fey", "celestial", "fiend"],   // optional: creature types to pick from; replaces the form's own type
    "role": "familiar",              // optional: "familiar" | "steed" | "phantom". One of each per caster (casting
                                     //   again replaces it). familiar: own initiative, can't attack, delivers touch
                                     //   spells, dismissed to a pocket and recalled. steed: shares the rider's
                                     //   self-only spells. phantom: any damage ends the spell; it fades over a minute
    "name": "Phantom Steed",         // optional: a name instead of the monster's
    "speed": 100,                    // optional: walking speed instead of the monster's
    "min_int": 6,                    // optional: Intelligence is raised to this
    "count": 1,                      // optional: how many appear
    "own_init": false, "no_attack": false, "dismissable": true   // optional overrides of the role's defaults
  }
}
```

How long it stays comes from the spell: with `duration_rounds` and no concentration it ends when the time is up
(rests count); with `concentration` it ends with the concentration; otherwise it stays until it drops to 0 hit
points (it vanishes) or its summoner dismisses it with an action.

`"special": "raise_undead"` (Animate Dead, Create Undead) raises the bodies of slain Small or Medium humanoids
within the spell's range as undead that serve the caster for 24 hours (they act right after the caster; when the
time is up they turn hostile). With no body in reach, the casting renews the hold over undead raised before.
It reads a `raise` block:

```jsonc
"combat": {
  "target": "self",
  "special": "raise_undead",
  "raise": {
    "tiers": [[3, {"skeleton": 1, "zombie": 1}]],   // [slot level, {monster id: how many}]; the highest tier the slot reaches
    "per_slot": 2,                   // optional: more of each per slot level above the spell's own
    "reassert": 4,                   // how many undead a casting keeps control of instead
    "reassert_per_slot": 2           // optional: more per slot level above the spell's own
  }
}
```

Marker-only `special` values (no handler; the generic path or a hook does the work): `aid` (max HP rise),
`counterspell`, `hellish_rebuke` (reactions cast automatically), `divine_favor`, `false_life`.
Reaction spells cast automatically by the engine when they matter: Shield, Counterspell, Hellish Rebuke,
Absorb Elements, Silvery Barbs, Temporal Shunt (only for a leveled spell or an attack on an ally at half HP or less).

### More `combat` keys

Targeting and filters
```jsonc
  "only_types": ["humanoid"],   // creature types the spell can affect (Charm Person); PCs count as humanoid
  "immune_types": ["undead"],   // creature types it can't affect (Cause Fear)
  "max_int": 3,                 // creatures with higher INT are unaffected (Animal Friendship)
  "near_first": 30,             // extra targets must be within this many ft of the first (Chain Lightning, Acid Splash)
  "save_only_hostile": true,    // allies choose to fail the save (Levitate, Resilient Sphere)
  "area_per_slot": 20,          // area size grows per slot level above base (Fog Cloud, Confusion)
  "area": {"shape": "wall", "size": 60, "width": 5}   // a wall centred on the point, across the caster's line of sight
```
Damage and saves
```jsonc
  "no_save_damage": true,       // the damage lands even on a successful save (Feeblemind)
  "min_hp": 1,                  // the damage can't drop the target below this (Harm)
  "reduce_max_hp": true,        // a failed save lowers max HP by the damage taken (Harm)
  "save_ends_spell": true,      // a successful save ends the concentration spell (Enervation)
  "drain": true,                // the caster regains half the damage dealt (Enervation; also a sustain key)
  "effect_save": "con",         // attack spells: the effect also needs a failed save (Ray of Sickness)
  "burst": {"radius": 5, "save": "dex", "half_on_save": false, "damage": [...], "upcast": "1d6", "spare_caster": true},
                                // attack spells: damage around the target after the attack, hit or miss (Ice Knife)
  "choose_type": ["fire", "cold"],  // the caster picks an element (UI popup -> opts.dtype); sets the effect's
                                // extra_damage type, single resistance, or elemental_bane type (Fire Shield: "cold" = chill)
```
Forced movement (top-level for a failed save or a hit; also zone/aura data)
```jsonc
  "push": 10, "pull": 10,       // away from / toward the caster
  "push_center": 10, "pull_center": 20,  // away from / toward the area's centre (Dust Devil, Maelstrom, Gravity Sinkhole)
  "random_move": 5,             // a random direction (Infestation)
  "max_size": "large",          // largest size moved
  "move_per_slot": 5,           // extra feet per slot level (Pulse Wave)
  "flee": true                  // the target uses its reaction to run from the caster (Dissonant Whispers)
```
On the caster
```jsonc
  "self_effect": { ... },       // an effect put on the caster as well (Draconic Transformation's wings, Zephyr Strike's charge)
  "repeat": {                   // something the caster can do again while the spell lasts (shown as an action)
    "cost": "action",           // action | bonus | attack (Attack action: Extra Attack applies) | free
    "combat": { ... },          // resolved like a spell. Extra keys: "weapon_attack": true (Shadow Blade),
                                //   "move_zone": true (move this spell's zone to the point; Flaming Sphere, Dawn)
    "uses": 7, "uses_per_slot": 2, "per_use": 2,   // limited shots (Crown of Stars; Melf's meteors fire two per use)
    "same_turn": true,          // usable on the casting turn (Flame Blade, Aura of Vitality)
    "range": 60, "label": "...", "desc": "...",
    "move": 30, "ram": true,    // move_zone: max distance; creatures in the new spot are caught at once
    "origin": "cell",           // the area starts at the point picked when casting (Illusory Dragon's breath)
    "ends_spell": true,         // using it ends the spell (Holy Weapon's burst, detonating Delayed Blast Fireball)
    "rounds": 14400             // how long the action stays available if not the spell's duration (Goodberry)
  }
```
### More `effect` keys
```jsonc
  "mods": {
    "immune": ["fire"],                 // damage immunities (Invulnerability, Mind Blank, Investitures)
    "no_fly": true,                     // can't fly (Earthbind)
    "no_provoke": true,                 // movement provokes no opportunity attacks (Zephyr Strike, Kinetic Jaunt)
    "pass_creatures": true,             // can move through any creature's space (Kinetic Jaunt)
    "leash": 30,                        // can't willingly move farther than this from the caster (Compelled Duel)
    "dis_unless_src": true,             // disadvantage on attacks against anyone but the caster (Compelled Duel)
    "grants_disadvantage_ranged": true, // ranged weapon attacks against the creature have disadvantage (Warding Wind)
    "save_dis": ["str"],                // disadvantage on these saves (Power Word Pain, Reduce)
    "max_speed": 10,                    // speed can't exceed this (Power Word Pain)
    "exhaustion": 1,                    // levels of exhaustion (2: half speed, 3: disadvantage on attacks and saves, 5: speed 0)
    "no_invisible": true,               // can't benefit from being invisible (Faerie Fire)
    "see_invisible": true,              // sees invisible creatures as if by truesight (See Invisibility)
    "no_spells": true,                  // can't cast spells (Feeblemind)
    "weapon_damage_penalty": "1d4",     // weapon damage reduced (Reduce)
    "elemental_bane": {"type": "fire", "dice": "2d6"},   // that type ignores resistance and adds 2d6 once a turn
    "cond_immune_vs": {"types": ["undead"], "conds": ["charmed", "frightened"]}  // Protection from Evil and Good
  },
  "mods_per_slot": {"speed": 5},        // numeric mods that grow per slot level (Ashardalon's Stride)
  "slot_tiers": [{"slot": 4, "mods": {...}}],  // mods replaced at set slot levels (Magic Weapon, Elemental Weapon)
  "upcast_every": 2,                    // extra_damage upcast dice every N slot levels (Spirit Shroud)
  "until_target_turn_end": true,        // lasts until the end of the target's next turn (Mind Whip, Frostbite)
  "extra_conditions": ["prone"],        // further conditions added with the effect (Hideous Laughter)
  "save_on_damage_adv": true,           // the save when damaged has advantage (Hideous Laughter)
  "save_count": {"ability": "con", "fails": 3, "successes": 3, "on_fail": {effect}},  // Flesh to Stone, Contagion
  "escape_dc": 20,                      // fixed escape DC instead of the spell's (Maze)
  "escape_save": true,                  // the escape action makes a saving throw, not a check (Otto's Irresistible Dance)
  "escape_auto": true,                  // the escape action always works (scraping off Caustic Brew)
  "pocket": "maze",                     // the creature is cut off from everything else (Maze, Resilient Sphere)
  "retaliate": {"dice": "2d8", "type": "fire"},   // melee attackers within 5 ft take this (Fire Shield)
  "trail": {"dice": "1d6", "type": "fire", "upcast": "1d6"},  // creatures the bearer moves near take this (Ashardalon's Stride)
  "no_conc": true,                      // outlasts the spell's concentration (Holy Weapon's blindness)
  // weapon riders on the caster:
  "one_hit": true,                      // spent by the next weapon hit (Zephyr Strike, Hail of Thorns)
  "ranged_only": true, "melee_only": true,
  "spent_on_miss": true,                // also spent by a miss (Zephyr Strike)
  "on_miss": {"half_extra": true},      // a miss still deals half the extra damage (and the on_hit burst) (Lightning Arrow)
  "any_attack": true, "within": 10, "no_heal_on_hit": true,   // Spirit Shroud: spell attacks too, only within 10 ft
  "on_hit": {"burst": {...}, "banish_below": 50, "mods": {...}, "save_ends": true}  // more smite riders
  // tick_damage: "spell_ends": false = a successful save frees only that creature (Weird)
  // tags: dominated (fights for the caster), confused, crown_of_madness, mind_whip, blink, reality_break, warding_bond, pacified
```
### More `zone` keys
```jsonc
  "trigger": "none",            // never triggers (terrain or flags only: Darkness, Silence, Entangle's plants)
  "obscure": "darkness",        // heavily obscured: creatures inside can't see or be seen ("darkness": truesight / Devil's Sight see through)
  "silence": true,              // no verbal spells inside, immune to thunder
  "reveal": true,               // nothing inside can be invisible (Sickening Radiance)
  "heal": "1d6",                // heals the caster's side instead (Healing Spirit); "upcast_heal" from the spell
  "uses": 4, "uses_per_slot": 2, "uses_mod": true,   // limited triggers (Cordon of Arrows; Healing Spirit: 1 + mod, min 2)
  "conc_check": true,           // concentrating creatures inside save or lose it (Sleet Storm, Earthquake)
  "poison_gas": true,           // creatures immune to poison are unaffected (Stinking Cloud)
  "lose_action": true,          // a failed save costs the creature its action (Stinking Cloud)
  "not_caster": true,           // never affects the caster (Dust Devil)
  "storm": true,                // Storm of Vengeance's round-by-round stages
  // an effect with "stacking": true adds a new copy on each failure (Sickening Radiance's exhaustion)
```

---------------------------------------------------------------------------------------------------
## monsters*.json  (SRD 5.1 creatures, plus the low-level Monster Manual staples in monsters_low.json)

```jsonc
{
  "id": "goblin",
  "name": "Goblin",
  "size": "small",                  // tiny small medium large huge gargantuan
  "type": "humanoid",               // aberration beast celestial construct dragon elemental fey fiend giant humanoid monstrosity ooze plant undead
  "alignment": "neutral evil",
  "cr": 0.25,
  "xp": 50,
  "ac": 15,
  "ac_note": "leather armor, shield",
  "hp": 7,
  "hit_dice": "2d6",
  "speed": 30, "fly": 0, "swim": 0, "climb": 0,
  "scores": {"str": 8, "dex": 14, "con": 10, "int": 10, "wis": 8, "cha": 8},
  "prof": 2,
  "saves": {"dex": 4},              // ONLY proficient saves, total bonus
  "skills": {"stealth": 6},
  "resist": [], "immune": [], "vulnerable": [], "condition_immune": [],
  "senses": "darkvision 60 ft., passive Perception 9",
  "languages": "Common, Goblin",
  "traits": [
    {"name": "Nimble Escape", "desc": "Can Disengage or Hide as a bonus action.", "tag": "nimble_escape"}
  ],
  // Engine-understood trait tags: pack_tactics, nimble_escape, magic_resistance, undead_fortitude,
  // sunlight_sensitivity, aggressive, regeneration (+ "value": 10), pounce, charge, rampage, keen_senses,
  // brute (extra weapon die, already baked into damage), flyby, legendary_resistance (+ "value": 3), avoidance,
  // spider_climb, amphibious, incorporeal_movement, false_appearance, reckless, martial_advantage, surprise_attack
  "actions": [
    {"name": "Multiattack", "kind": "multiattack", "sequence": ["Bite", "Claw", "Claw"], "desc": "One bite, two claws."},
    {"name": "Scimitar", "kind": "melee", "to_hit": 4, "reach": 5,
     "damage": [{"dice": "1d6+2", "type": "slashing"}]},
    {"name": "Shortbow", "kind": "ranged", "to_hit": 4, "range": 80, "long_range": 320,
     "damage": [{"dice": "1d6+2", "type": "piercing"}]},
    {"name": "Bite", "kind": "melee", "to_hit": 4, "reach": 5, "damage": [{"dice": "2d4+2", "type": "piercing"}],
     "on_hit": {"save": "str", "dc": 11, "condition": "prone"}},          // on_hit: save (optional) + condition and/or extra damage
    {"name": "Fire Breath", "kind": "save", "save": "dex", "dc": 13, "area": {"shape": "cone", "size": 15},
     "damage": [{"dice": "6d6", "type": "fire"}], "half_on_save": true, "recharge": 5},   // recharge 5 = "Recharge 5-6"
    {"name": "Frightful Presence", "kind": "save", "save": "wis", "dc": 13, "area": {"shape": "emanation", "size": 120},
     "condition": "frightened", "save_ends": true, "duration_rounds": 10},
    {"name": "Heal Self", "kind": "special", "desc": "..."}     // kind special = described only, not automated
  ],
  // on_hit keys: save, dc, condition, duration_rounds, save_ends, damage (extra parts on hit, halved on save if half_on_save), escape_dc (grapple)
  "bonus_actions": [],
  "reactions": [{"name": "Parry", "kind": "special", "desc": "Adds 2 to AC against one melee attack that would hit."}],
  "legendary_actions": [],
  "spellcasting": {                  // optional; spells are ids from spells*.json
    "ability": "int", "dc": 13, "attack": 5,
    "slots": [4, 3, 2],              // slots per level, index 0 = 1st level
    "at_will": ["fire_bolt", "mage_hand"],
    "spells": ["magic_missile", "shield", "misty_step", "fireball"]
  },
  "token_color": "#4a7a3a",          // hex colour for the default token
  "icon": "wolf"                     // optional token icon: wolf kobold goblin orc skull ghost spider rat bear snake dragon hood helm hat
                                     // (omit to use the built-in default for the monster id, see scripts/ui/monster_icons.gd)
}
```

Notes: a monster's `burrow` speed is written as a trait (the engine has no burrowing yet). The monster editor
(`scripts/ui/monster_editor.gd`) edits saves (proficient ones, ability modifier + the CR's proficiency bonus),
skills, senses, free-text traits, save abilities (`kind: "save"`) and an attack's `on_hit`; traits copied from a
bestiary monster keep their `tag`.

---------------------------------------------------------------------------------------------------
## features.json  (class, subclass and racial feature text)

A list of `{"id", "name", "desc", "auto"?}`. A class or subclass `features` map in `classes.json` names ids; the
character sheet shows `name` and `desc` for each. An id with no entry shows "See your rulebook". `auto: true`
marks features the game applies itself. Every id at levels 1 to 5 has an entry (`tests/content_test.gd` checks).

---------------------------------------------------------------------------------------------------
## items*.json  (weapons, armor, gear, magic items)

Every file matching `items*.json` is loaded into one item table (`items.json`: weapons, armor and the
shield; `items_gear.json`: adventuring gear, tools, focuses, packs, consumables, ammunition, trade goods and
silvered variants; `items_magic.json`: magic items). The code that uses them is `scripts/core/inventory.gd`
(`Inventory`).

Common keys
- `kind`: `weapon`, `armor`, `shield`, `gear`, `special` (a mundane variant made from a base item, such as a
  silvered weapon) or `magic`.
- `price`: list price in **copper pieces** (1 gp = 100). `lb`: weight in pounds (decimals allowed).
- `bundle`: sold in bundles of this many (ammunition: `"bundle": 20`). `price` and `lb` are for the whole
  bundle; inventory entries count single pieces, and buying `qty` bundles gives `qty × bundle` pieces.
- `desc`: a short description in your own words.

Weapons and armor keep their existing keys (`category`, `damage`, `type`, `props`, `range`, `base`,
`dex_max`, `str`, `stealth_dis`...). A weapon with the `ammunition` property names what it shoots in `ammo`
(`"arrows"`, `"crossbow_bolts"`, `"sling_bullets"`, `"blowgun_needles"`).

Gear (`kind: "gear"`)
- `cat`: `adventuring`, `food`, `light`, `clothing`, `ammo`, `consumable`, `tool`, `focus`, `pack` or
  `treasure` (gems and art objects: shops pay their full price) (decides which shops sell it and where the
  item picker lists it).
- `contents`: for a pack, `[[item id, count], ...]`. Buying one unpacks it; it weighs what's in it.
- `light`: `{"ft": reach in feet (bright + dim), "bright": feet of bright light (optional, default half of ft),
  "hours": burn time, "fuel": "oil" (optional), "cone": true (optional: a bullseye lantern's beam, pointing where
  its bearer last moved or aimed)}`. Lighting a torch or candle uses it up; a lantern or lamp burns a flask of
  `oil`. A lit light can be seen by everyone (fog of war), and lights its area for the rules (scripts/core/lighting.gd).
  Spells shed light the same way: a zone's `"light": {"bright", "ft"}` (Dancing Lights, Daylight, Flaming Sphere),
  or `"special": "light_spell"` with `"light"` for light on the touched creature (Light, Continual Flame).
- `charges`: uses (a healer's kit has 10).
- `martial`: a martial weapon used from the pack (the net): proficiency comes from martial weapons.
- `use`: what the hotbar action does:
  - `{"type": "throw", "range": 20, "damage": "2d6", "dtype": "acid", "vs": ["undead"] (optional), "burn": true (optional)}`
  - `{"type": "drink", "effect": "antitoxin"}`
  - `{"type": "stabilize"}`
  - `{"type": "net", "range": 5, "long_range": 15}`: restrains a Large or smaller target (DC 10 Strength to escape).
  - `{"type": "coat", "dice": "1d4", "dc": 10}`: poison a weapon (next hit) or three pieces of ammunition.
  - `{"type": "zone", "zone": "caltrops" | "ball_bearings"}`: scatter it; the zone itself is `Inventory.ZONES`.
  - `{"type": "oil", "bonus": 3, "rounds": 600}`: Oil of Sharpness on the weapon in hand (outside a fight).

Variants (`kind: "special"`) and magic items (`kind: "magic"`)
- `type` (magic): `weapon`, `armor`, `shield`, `wondrous`, `ring`, `wand`, `rod`, `staff`, `potion`, `oil`,
  `scroll` or `ammunition`.
- `rarity`: `common`, `uncommon`, `rare`, `very_rare` or `legendary`.
- `attune`: `true`, `"spellcaster"`, or a class id such as `"warlock"` (omit for none). Attuning and ending
  an attunement are queued on the entry (`pend`: `"on"` / `"off"`, `pend_n`: order) and happen at the next rest.
- `cursed`: `true` for a cursed item (none ships with the game yet; a custom item may set it, and so may a
  single inventory entry). Remove Curse breaks the owner's attunement to it at once (`Inventory.break_curses`).
- `slot`: for worn items: `ring` (two allowed), `cloak`, `hands`, `head`, `neck`, `belt`, `boots` or `eyes`.
- `base_kind`: `weapon`, `armor` or `ammo` for items made from an ordinary one (the inventory entry stores
  which as `base`). Optional limits: `base_ids` (allowed ids), `base_cats` (allowed armor categories),
  `base_not` (excluded ids). `name_fmt`: the name, with `%s` for the base item ("%s +1" makes "Longsword +1";
  without `%s` it's the whole name, "Sun Blade"). The price adds the base item's price (one piece of a bundle).
- `choose_dtype`: the item has a damage type (Potion or Ring of Resistance), stored on the entry as `dtype`.
- `charges` and `recharge` (dice regained at dawn, or `"full"`). `charges_roll`: dice for the starting
  charges instead (a Necklace of Fireballs' `"1d6+3"` beads).
- `potion`: `{"heal": "2d4+2"}`, `{"temp_hp": 10, "bless": true, "rounds": 600}`, `{"resist": "choice" | "all", "rounds": 600}`,
  `{"climb": true}`, `{"breath": {"dice", "type", "dc", "range", "uses"}}`, `{"set_str": 21}`, `{"haste": true}`,
  `{"invisible": true}`, `{"cure": [conditions]}` (with `"rounds"` for how long it lasts).
- `scroll`: `{"level": 1, "dc": 13, "attack": 5}`. The entry stores the spell as `spell`.
- `effects` (applied while the item is active, that is worn if it's worn, attuned if it needs attunement, and not in a bag):
  - `bonus`: a weapon's (or ammunition's) attack and damage bonus, or an armor or shield's AC bonus.
  - `extra`: `[{"dice", "type"}]` extra weapon damage. `magic`: the weapon counts as magical. `silver`: silvered.
  - `ignite`: `{"ft": light, "hilt": true (optional)}`: a bonus action lights it (entry `lit`); `extra` damage
    and the light only count while lit, and with `hilt` there is no weapon at all until then (Sun Blade).
  - `dtype`: the weapon deals this damage type instead. `finesse`: it gains finesse. `prof_as`: weapon ids
    whose proficiency counts for it.
  - `vs`: `[{"types": [creature types], "dice", "type": damage type or "weapon"}]` extra damage against those
    creatures. `crit_extra`: dice added on a natural 20. `slayer_prone`: `{"types", "dc"}` Strength save or
    prone. `disrupt`: `{"types", "hp", "dc"}` Wisdom save or destroyed at that many hit points or fewer.
  - `venom`: `{"dc", "dice", "rounds"}` an action (one charge) coats the blade for its next hit.
  - `bolt`: `{"dice", "dc", "len"}` a Javelin of Lightning's line of lightning (one charge).
  - `light_ft`: light it sheds while active (Mace of Disruption).
  - `toggle`: `{"kind": "speed" | "fly", "name"}` boots switched on with a bonus action; `charges` are rounds.
  - `ac`, `ac_unarmored` (only without armor and shield), `saves`, `checks`, `passive` (passive Perception).
  - `set_score`: `{"str": 19}`. `darkvision`: feet. `speed_min`: feet (it also ignores encumbrance).
  - `spell_attack`, `spell_dc_warlock`. `resist`: `[types]`, or `resist_choice` (uses the entry's `dtype`).
  - `init_adv`. `no_stealth_dis`, `no_str_req` (armor). `container`: capacity in pounds (its contents weigh nothing).
  - `cast`: `{"spell": id, "max_level": 3 | "fixed": true, "dc": 15 (optional), "range": 60 (optional),
    "beads": true (optional: spent beads are gone, and so is the item with none left)}`, a spell paid with charges.
  - `casts`: `[{"spell", "cost"}]`, several spells at a fixed cost in charges each (a staff).
  - `store`: levels of spells a Ring of Spell Storing holds (entry `stored`: `[{"spell", "level", "dc", "attack", "by"}]`).
  - `pearl`: the highest slot level a Pearl of Power restores.
  - `tags`: engine tags given to the wearer: `adamantine`, `wound_closure`, `mm_immune`, `stealth_adv`,
    `missile_snaring`, `displacement`, `arrow_catching`.

Character sheets store `coins` (`{"pp", "gp", "ep", "sp", "cp"}`) and `inventory`, a list of entries
`{"uid", "id", "qty", "eq", "alt", "att", "pend", "base", "charges", "spell", "dtype", "in", "lit", "infused",
"stored", "pcs"}` (see the top of `inventory.gd`): `eq` in hand or worn, `alt` in the other weapon set, `pcs`
ammunition counted in pieces (older sheets counted bundles and are converted when loaded), `infused` an
artificer infusion on the item (`enhanced_weapon`, `enhanced_defense`, `enhanced_arcane_focus`,
`repeating_shot`, `radiant_weapon`, or `replicate_magic_item` for an item that only exists while infused).
A sheet may also list extra tool proficiencies in `tools` (item ids) and, for a wizard, `spellbook`.
Loot in map files may hold coins (`gp`, `sp`...), healing potions by id with a count, `items` (weapon ids
laid on the ground) and `gear` (inventory entries).

Game state (Session) keeps the open shop in `shop`: `{"kind", "name", "markup", "buyback", "magic_buyback",
"magic_max", "stock": [ids], "qty": {id: how many are left}}` (ids missing from `qty` are unlimited), and
the DM's settings `treasure` (`mindless`, `humanoids`, `all` or `off`) and `attune_free`.
