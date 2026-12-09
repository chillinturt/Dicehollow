class_name CalendarPanel
extends VBoxContainer
## The calendar window (GameCalendar): the day of the run, the time, the season and how long until it ends,
## the parts of the day, challenges the party has been warned of, and what has come so far. In Adventure mode
## the party can wait here (an hour, or until dawn, noon, dusk or night). The DM also sees when the next raid
## and boss are due, moves time on, brings one on now, and sets the calendar up for any game: raids and season
## bosses on or off, the day-night light, days between raids and the season's length. Changes go out as
## requests (request_made) for battle.gd to send.

signal request_made(req: Dictionary)

var dm := false
var _get_cid: Callable   # -> the viewer's character id ("" when none)
var _key := ""
var _body: VBoxContainer

func _init(for_dm: bool, get_cid: Callable) -> void:
	dm = for_dm
	_get_cid = get_cid
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = UIKit.vbox(8)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc := UIKit.scroll(UIKit.margin(_body, 4))
	UIKit.expand(sc, true, true)
	add_child(sc)
	refresh()

## Rebuild when the time or the calendar has changed (or `force`).
func refresh(force := false) -> void:
	var st: Dictionary = Session.vstate
	var fed: Array = []   # food and water: what the party carries and has eaten (GameCalendar.FOOD)
	if st.get("cal", {}).get("food", false):
		for o in st.get("combatants", {}).values():
			if str(o.get("kind", "")) == "pc" and str(o.get("team", "")) == "party":
				fed.append([o.get("sus", {}), GameCalendar.FOOD.rations(o), GameCalendar.FOOD.water_pints(o)])
		fed.append(GameCalendar.FOOD.stores_stock(st))
	var key := "%d|%s|%s|%s|%d" % [int(st.get("clock", 0)), str(st.get("cal", {}).hash()), str(st.get("in_combat", false)), str(_get_cid.call()), fed.hash()]
	if key == _key and not force:
		return
	_key = key
	UIKit.clear(_body)
	var cal := GameCalendar.cal_of(st)
	_body.add_child(UIKit.header(GameCalendar.short_label(st), 24))
	_body.add_child(UIKit.lbl(GameCalendar.long_label(st), 15, UIKit.MUTED))
	# The season: a dot per day, the boss's day last.
	var sd := GameCalendar.season_days(st)
	var today := GameCalendar.day_of_season(st)
	var dots := ""
	for d in range(1, sd + 1):
		dots += ("💀" if d == sd else ("●" if d <= today else "○"))
	var left := GameCalendar.days_to_season_end(st)
	var sea := GameCalendar.season(st)
	_body.add_child(UIKit.lbl("%s %s   %s" % [GameCalendar.SEASON_ICONS[sea], GameCalendar.SEASONS[sea], dots], 16))
	_body.add_child(UIKit.lbl(("The season ends today: %s comes next." % GameCalendar.SEASONS[(sea + 1) % 4]) if left == 0 else
		"%d day%s left of %s, then %s." % [left, "" if left == 1 else "s", GameCalendar.SEASONS[sea], GameCalendar.SEASONS[(sea + 1) % 4]], 14, UIKit.MUTED))
	var parts: Array = []
	for p in GameCalendar.PHASES.slice(1):
		parts.append("%s %s %02d:00" % [str(p[4]), str(p[2]), int(p[0])])
	_body.add_child(UIKit.lbl("  ·  ".join(parts) + ("   (the light follows the sun)" if cal.get("light", false) else ""), 13, UIKit.MUTED))
	# What the party knows is coming.
	var warned := GameCalendar.warnings(st)
	if cal.get("events", false):
		var how := UIKit.rich("[color=#a59cb5]Every %d days or so (give or take one) something comes hunting the party: what depends on the land you're in and how strong you are. On the last day of each season, at 20:00, something far worse comes. Warnings come first: 2 hours before a raid, at 08:00 on a boss's day. A rest or a wait that a challenge falls in is cut short.[/color]" % int(cal.get("raid_every", GameCalendar.RAID_EVERY)))
		_body.add_child(how)
	elif dm:
		_body.add_child(UIKit.lbl("Raids and season bosses are off in this game.", 14, UIKit.MUTED))
	for w in warned:
		var r := UIKit.rich("[color=#ff9c8f][b]⚠ %s[/b][/color]\n[color=#e8c8c0]%s[/color]" % ["The season's terror" if w[0] == "boss" else "A raid", str(w[2])])
		_body.add_child(UIKit.panel(r, Color("#2b1a1f"), Color("#8f3a3a")))
	# Waiting.
	var cid := str(_get_cid.call())
	var can_wait: bool = not st.get("in_combat", false) and (dm or (Adventure.on(st) and cid != ""))
	if can_wait:
		var wsec := UIKit.section(_body, "⏳ Wait", "cal.wait", true, "Let time pass without resting (no enemy may be near)")
		var row := UIKit.hbox(4)
		for w in [["hour", "1 hour"], ["dawn", "Until dawn"], ["noon", "Until noon"], ["dusk", "Until dusk"], ["night", "Until night"]]:
			var what: String = w[0]
			row.add_child(UIKit.expand(UIKit.btn(str(w[1]), func(): request_made.emit({"type": "adv_wait", "cid": cid, "what": what}),
				"Wait %s" % ("an hour" if what == "hour" else "until " + what))))
		wsec.add_child(row)
	# Food and water (GameCalendar.FOOD).
	if cal.get("food", false):
		var fsec := UIKit.section(_body, "🍞 Food and water", "cal.food", true, "PHB rules: a day's ration and a gallon of water each, taken from the packs at the day's end")
		var hot := bool(cal.get("hot", false))
		fsec.add_child(UIKit.lbl("Each character eats 1 ration and drinks %s a day. Missing meals or water brings exhaustion, and a long rest without food and drink takes none off. Rivers, lakes and town wells fill your waterskins as you pass." % ("2 gallons (it's hot here)" if hot else "1 gallon (two waterskins)"), 13, UIKit.MUTED))
		var pcs: Array = st.get("combatants", {}).values().filter(func(o): return str(o.get("kind", "")) == "pc" and str(o.get("team", "")) == "party")
		for o in pcs:
			var oid := str(o.get("id", ""))
			var row2 := UIKit.hbox(6)
			row2.add_child(UIKit.expand(UIKit.lbl(GameCalendar.FOOD.status(st, o), 14)))
			if (dm or oid == cid) and GameCalendar.FOOD.needs(null, o):
				var b := UIKit.btn("🌿 Forage", func(): request_made.emit({"type": "forage", "cid": oid}),
					"Spend an hour living off the land: Wisdom (Survival), DC 10 where food is plentiful, 15 where it's scarce, 20 in the barest lands. Finds 1d6 + WIS lb of food and gallons of water. Once a day.")
				b.disabled = st.get("in_combat", false)
				row2.add_child(b)
				var half := bool(o.get("sus", {}).get("half", false)) if o.get("sus", null) is Dictionary else false
				row2.add_child(UIKit.check("Half rations", half, func(on): request_made.emit({"type": "half_rations", "cid": oid, "on": on})))
			fsec.add_child(row2)
		# The party's shared stores: pack animals, carts and wagons, ship holds, floating disks.
		var stores: Array = GameCalendar.FOOD.stores_of(st)
		if not stores.is_empty():
			var sk: Array = GameCalendar.FOOD.stores_stock(st)
			var names: Array = stores.map(func(x): return str(x.name))
			fsec.add_child(UIKit.lbl("📦 Shared stores (%s): %d ration%s, %s of %s water. Anyone within 60 ft eats and drinks from them when their own pack runs out." % [
				", ".join(names), int(sk[0]), "" if int(sk[0]) == 1 else "s", GameCalendar.FOOD._gal(int(sk[1])), GameCalendar.FOOD._gal(int(sk[2]))], 14))
	# What has come so far.
	var hist: Array = cal.get("history", [])
	var hsec := UIKit.section(_body, "📜 What has come (%d)" % hist.size(), "cal.history", true)
	if hist.is_empty():
		hsec.add_child(UIKit.lbl("Nothing yet.", 14, UIKit.MUTED))
	var off := int(cal.get("offset", GameCalendar.START_HOUR * GameCalendar.HOUR))
	for i in range(hist.size() - 1, maxi(-1, hist.size() - 13), -1):
		var e: Dictionary = hist[i]
		var t := int(e.get("at", 0)) + off
		var res := {"beaten": "[color=#9fe0a0]beaten[/color]", "came": "[color=#ff9c8f]came[/color]"}.get(str(e.get("result", "came")), str(e.get("result", "")))
		hsec.add_child(UIKit.rich("Day %d, %s · %s %s: %s" % [GameCalendar.day_of(t), GameCalendar.clock_text(t), "💀" if e.get("kind", "") == "boss" else "⚔",
			str(e.get("name", "")), res]))
	if dm:
		_build_dm(st, cal)

func _build_dm(st: Dictionary, cal: Dictionary) -> void:
	var sec := UIKit.section(_body, "🎲 DM: time and challenges", "cal.dm", true, "Only you see this")
	var now := int(st.get("clock", 0))
	if cal.get("events", false) and cal.has("next_raid"):
		var raid: Dictionary = cal.get("raid", {}) if cal.get("raid", null) is Dictionary else {}
		var boss: Dictionary = cal.get("boss", {}) if cal.get("boss", null) is Dictionary else {}
		sec.add_child(UIKit.lbl("Next raid in %s%s" % [GameCalendar.span_text(int(cal.next_raid) - now), (": " + str(raid.get("name", ""))) if raid.get("warned", false) else " (chosen at the warning)"], 14))
		sec.add_child(UIKit.lbl("Season boss in %s%s" % [GameCalendar.span_text(int(cal.get("next_boss", now)) - now), (": " + str(boss.get("name", ""))) if boss.get("warned", false) else " (chosen at the warning)"], 14))
	var trow := UIKit.hbox(4)
	trow.add_child(UIKit.lbl("Move time on:", 14, UIKit.MUTED))
	for a in [["+10 min", GameCalendar.MINUTE * 10], ["+1 h", GameCalendar.HOUR], ["+8 h", GameCalendar.HOUR * 8], ["+1 day", GameCalendar.DAY]]:
		var n: int = a[1]
		var b := UIKit.btn(str(a[0]), func(): request_made.emit({"type": "dm_time", "rounds": n}), "Time passes (effects run down; no rest)")
		b.disabled = st.get("in_combat", false)
		trow.add_child(UIKit.expand(b))
	sec.add_child(trow)
	var urow := UIKit.hbox(4)
	urow.add_child(UIKit.lbl("Until:", 14, UIKit.MUTED))
	for w in [["dawn", "Dawn"], ["noon", "Noon"], ["dusk", "Dusk"], ["midnight", "Midnight"]]:
		var what: String = w[0]
		var b2 := UIKit.btn(str(w[1]), func(): request_made.emit({"type": "dm_time", "what": what}))
		b2.disabled = st.get("in_combat", false)
		urow.add_child(UIKit.expand(b2))
	sec.add_child(urow)
	sec.add_child(UIKit.check("Raids and season bosses", bool(cal.get("events", false)),
		func(on): request_made.emit({"type": "dm_cal", "events": on})))
	sec.add_child(UIKit.check("Food and water (PHB): rations and water used up each day", bool(cal.get("food", false)),
		func(on): request_made.emit({"type": "dm_cal", "food": on})))
	sec.add_child(UIKit.check("The time of day sets the light (day, dusk, night)", bool(cal.get("light", false)),
		func(on): request_made.emit({"type": "dm_cal", "light": on})))
	var srow := UIKit.hbox(6)
	srow.add_child(UIKit.lbl("Days between raids", 14))
	srow.add_child(UIKit.spin(1, 30, int(cal.get("raid_every", GameCalendar.RAID_EVERY)), func(v): request_made.emit({"type": "dm_cal", "raid_every": int(v)})))
	srow.add_child(UIKit.lbl("Season length (days)", 14))
	srow.add_child(UIKit.spin(3, 90, int(cal.get("season_days", GameCalendar.SEASON_DAYS)), func(v): request_made.emit({"type": "dm_cal", "season_days": int(v)})))
	sec.add_child(srow)
	var nrow := UIKit.hbox(4)
	nrow.add_child(UIKit.expand(UIKit.btn("⚔ A raid now", func(): request_made.emit({"type": "dm_event_now", "kind": "raid"}), "The next raid comes at once (warning first), built for this party and this land")))
	nrow.add_child(UIKit.expand(UIKit.btn("💀 The season's boss now", func(): request_made.emit({"type": "dm_event_now", "kind": "boss"}), "The season's boss comes at once (warning first)")))
	sec.add_child(nrow)
