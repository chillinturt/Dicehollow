class_name TalkPanel
extends VBoxContainer
## Talking with an NPC (Quests): who they are, what they say about themselves, the work they offer (Accept), and
## quests to hand in to them (Hand in). Asks go out as requests (request_made) for battle.gd to send.

signal request_made(req: Dictionary)

var _get_c: Callable     # -> the character doing the talking ({} when none, e.g. the DM looking)
var _get_npc: Callable   # -> the NPC object ({} once it's gone)
var _key := 0

func _init(get_c: Callable, get_npc: Callable) -> void:
	_get_c = get_c
	_get_npc = get_npc
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _ready() -> void:
	refresh(true)

## Rebuild when what it shows has changed (or always with `force`).
func refresh(force := false) -> void:
	var o: Dictionary = _get_npc.call()
	var c: Dictionary = _get_c.call()
	var nid := str(o.get("nid", ""))
	var rel: Array = Quests.list(Session.vstate).filter(func(q): return str(q.get("giver", "")) == nid or nid in Quests.turn_in_at(q))
	var site_key := nid.substr(1, nid.find(":") - 1) if nid.begins_with("m") and ":" in nid else ""
	var k := hash([o, rel, c.get("inventory", []), c.get("pos", null), Session.vstate.get("quest_npc", {}).get(nid, {}), c.get("effects", []).size(), c.get("coins", {}),
		Sites.rec_of(Session.vstate.get("stream", {}), site_key) if site_key != "" else {}, Session.vstate.get("in_combat", false),
		MapObjects.HOLD.by_id(Session.vstate, nid.substr(3)) if nid.begins_with("hs:") else {}, c.get("hold_charter", "")])
	if k == _key and not force:
		return
	_key = k
	UIKit.clear(self)
	if o.is_empty():
		add_child(UIKit.lbl("They're gone.", 15, UIKit.MUTED))
		return
	# (Something to use at a minor site reads like a board: no portrait, no speech marks.)
	var thing := str(o.get("k", "")) in ["tower_stair", "shrine", "standing_stone", "toll_post"]
	var board := thing or str(o.get("k", "")) in ["board", "signpost", "waymark"]
	# Who: portrait, name and title.
	var head := UIKit.hbox(12)
	if not board:
		var tex: Texture2D = PortraitTemplates.preview(str(o.get("icon", "hood")), Color(str(o.get("color", "#5f6b73"))), 80)
		if tex:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.custom_minimum_size = Vector2(80, 80)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			head.add_child(tr)
	var hv := UIKit.vbox(2)
	UIKit.expand(hv)
	hv.add_child(UIKit.header(str(o.get("name", "")), 22))
	if str(o.get("title", "")) != "" and not board:
		hv.add_child(UIKit.lbl(str(o.title) + ((" of " + str(o.town)) if str(o.get("town", "")) != "" else ""), 14, UIKit.MUTED))
	head.add_child(hv)
	add_child(head)
	if str(o.get("greet", "")) != "":
		var g := UIKit.rich(("[i]%s[/i]" if board else "[i]\"%s\"[/i]") % _esc(str(o.greet)).trim_prefix("\"").trim_suffix("\""), true)
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(g)
	if str(o.get("story", "")) != "":
		var sec := UIKit.section(self, "About them" if not board else "About the board", "talk.story", true)
		var st := UIKit.rich(_esc(str(o.story)), true)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sec.add_child(st)
	# An innkeeper hears what travellers say: lairs nearby (Lairs.rumour).
	if str(o.get("role", "")) == "innkeeper" and Adventure.on(Session.vstate):
		var town := Quests._town_of_npc(o)
		# Kin hear one more (world generation 5: a character of the town's people in the party).
		var kin := town != Adventure.NO_TOWN and Adventure.peoples_on(Session.vstate.stream) and Adventure.party_kin(Session.vstate, Adventure.town_people(Session.vstate.stream, town))
		var rum := Lairs.rumour(Session.vstate.stream, town, 3 if kin else 2) if town != Adventure.NO_TOWN else ""
		# ...and of the smaller places off the road (Sites: world generation 7).
		var srum := Sites.rumour(Session.vstate.stream, town, 2 if kin else 1) if town != Adventure.NO_TOWN else ""
		if srum != "":
			rum = (rum + "\n\n" + srum) if rum != "" else srum
		# ...and the landmark folk steer by (Landmarks: world generation 8).
		var lrum: String = Landmarks.rumour(Session.vstate.stream, town) if town != Adventure.NO_TOWN else ""
		if lrum != "":
			rum = (rum + "\n\n" + lrum) if rum != "" else lrum
		if rum != "":
			var rs := UIKit.section(self, "What folk are saying", "talk.rumours", true)
			if kin:
				rs.add_child(UIKit.lbl("Kin of the town: you hear more than strangers do.", 12, UIKit.MUTED))
			var rt := UIKit.rich("[i]%s[/i]" % _esc(rum), true)
			rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rs.add_child(rt)
	# A healer's spellcasting services (an elven healers' grove).
	var svcs: Array = Quests.services_of(Session.vstate, o, c)
	if not svcs.is_empty():
		var ss := UIKit.section(self, "Services", "talk.services", true)
		# Armory chat 3: whose temple it is, and what that means for this character's purse.
		var deity := str(svcs[0].get("deity", ""))
		if deity != "":
			var da := Rules.deity_alignment(deity)
			var adj := int(svcs[0].get("adj", 0))
			var note := "In the name of %s (%s)." % [deity, Rules.alignment_name(da).to_lower()] if da != "" else "In the name of %s." % deity
			if adj < 0:
				note += " %s is kindred in spirit: %d%% off." % [str(c.get("name", "You")), -adj]
			elif adj > 0:
				note += " %s's ways are opposed to the temple's: %d%% more." % [str(c.get("name", "You")), adj]
			var dl := UIKit.lbl(note, 12, UIKit.MUTED)
			dl.name = "ServiceDeity"
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ss.add_child(dl)
		for sv in svcs:
			var row := UIKit.hbox(8)
			var info := UIKit.vbox(0)
			UIKit.expand(info)
			info.add_child(UIKit.lbl("%s — %d gp" % [str(sv.name), int(sv.gp)] + ((" (was %d)" % int(sv.base_gp)) if int(sv.get("adj", 0)) != 0 else ""), 15, UIKit.INK))
			info.add_child(UIKit.lbl(str(sv.get("text", "")), 12, UIKit.MUTED))
			row.add_child(info)
			var why := Quests.service_problem(Session.vengine, o, c, str(sv.id)) if not c.is_empty() else "Pick one of your characters first."
			var sid := str(sv.id)
			var b := UIKit.btn("Ask for it", func(): request_made.emit({"type": "npc_service", "npc": nid, "service": sid}), "%s casts it on %s" % [Quests.npc_name(o), str(c.get("name", "you"))])
			b.disabled = why != ""
			if why != "":
				b.tooltip_text = why
			row.add_child(b)
			ss.add_child(row)
	# An orc pit boss: a bout for a stake (TownRules).
	if str(o.get("role", "")) == "pitmaster" and Adventure.on(Session.vstate):
		_pit_section(o, c, nid)
	# A gnome master tinker: tool training (TownRules).
	if str(o.get("role", "")) == "trainer" and Adventure.on(Session.vstate):
		_train_section(o, c, nid)
	# A town's leader: builders for a stronghold (armory chat 28, Strongholds).
	if str(o.get("role", "")) == "leader" and Adventure.on(Session.vstate):
		_hold_section(o, c, nid)
	var eng: CombatEngine = Session.vengine
	# Something to do at a minor site (Sites): climb a watchtower, pray at a shrine, study standing stones, answer
	# a bandit toll.
	var steward := str(o.get("k", "")) == "hold_steward"
	if (thing or steward) and Adventure.on(Session.vstate):
		var acts: Array = Sites.actions(eng, c, o)
		if not acts.is_empty():
			var here := UIKit.section(self, "Here", "talk.site", true)
			for a in acts:
				var aid := str(a.id)
				var ab := UIKit.btn(str(a.label), func(): request_made.emit({"type": "site_use", "npc": nid, "act": aid}), str(a.tip))
				ab.disabled = str(a.why) != "" or aid == ""
				here.add_child(ab)
				if str(a.why) != "":
					ab.tooltip_text = str(a.why)
					here.add_child(UIKit.lbl(str(a.why), 12, UIKit.MUTED))
				elif str(a.tip) != "":
					here.add_child(UIKit.lbl(str(a.tip), 12, UIKit.MUTED))
	# Quests to hand in here.
	var hand: Array = Quests.handins(Session.vstate, nid)
	if not hand.is_empty():
		add_child(UIKit.lbl("To hand in", 17, UIKit.GOLD))
		for q in hand:
			var why := Quests.handin_problem(eng, q, o, c) if not c.is_empty() else "Pick one of your characters first."
			var card := _card(q, false)
			var b := UIKit.btn(("Hand over %s" % str(q.target.get("item", "it")).to_lower()) if Quests.goal_kind(q) == "deliver" else "Hand in",
				func(): request_made.emit({"type": "quest_turn_in", "qid": str(q.id), "npc": nid}), "Collect the reward: %s" % Quests.reward_text(q))
			b.disabled = why != "" or c.is_empty()
			if b.disabled and why != "":
				b.tooltip_text = why
				card.add_child(UIKit.lbl(why, 13, UIKit.MUTED))
			b.add_theme_color_override("font_color", UIKit.GOLD)
			card.add_child(b)
	# Work on offer.
	var offers: Array = Quests.offers(Session.vstate, nid)
	if not offers.is_empty():
		add_child(UIKit.lbl("Notices" if board else "Work on offer", 17, UIKit.GOLD))
		for q in offers:
			var card := _card(q, true)
			var b := UIKit.btn("Take it on", func(): request_made.emit({"type": "quest_accept", "qid": str(q.id), "npc": nid}),
				"Add it to the party's 🧭 Quests" + (". You'll carry %s." % str(q.target.get("item", "the parcel")).to_lower() if Quests.goal_kind(q) == "deliver" else ""))
			b.disabled = c.is_empty()
			card.add_child(b)
	# Under way for this giver, not ready yet.
	var going: Array = Quests.list(Session.vstate).filter(func(q): return str(q.get("giver", "")) == nid and Quests.status_of(q) == "active" and not q in hand)
	for q in going:
		var row := UIKit.rich("[color=#a59cb5]Under way:[/color] [b]%s[/b] — %s" % [_esc(str(q.title)), _esc(Quests.progress_text(eng, q))], true)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(row)
	if hand.is_empty() and offers.is_empty() and going.is_empty() and not thing and not steward:
		var nothing := "No new notices for now." if board else "\"Nothing I need from you right now. Safe travels.\""
		if Adventure.on(Session.vstate) and str(Quests.ROLES.get(str(o.get("role", "")), {}).get("gives", "")) != "":
			nothing += " Come back after a long rest."
		add_child(UIKit.lbl(nothing, 14, UIKit.MUTED))
	if c.is_empty():
		add_child(UIKit.lbl("Select one of your characters standing next to them to take on or hand in work.", 12, UIKit.MUTED))

## The fighting pit: who you'd face, the stake (at most 10 gp a level), and the button that starts the bout.
func _pit_section(o: Dictionary, c: Dictionary, nid: String) -> void:
	var ps := UIKit.section(self, "The fighting pit", "talk.pit", true)
	if c.is_empty():
		ps.add_child(UIKit.lbl("Pick one of your characters to fight.", 13, UIKit.MUTED))
		return
	var lvl := int(c.get("level", 1))
	var cap := TownRules.stake_cap(lvl)
	var opp := TownRules.pit_opponent(lvl)
	var foe := str(Data.monster(str(opp.mid)).get("name", opp.mid))
	ps.add_child(UIKit.lbl("%s would face a %s (%s)%s. Nonlethal: whoever drops is knocked out. A win pays back double the stake; one bout a day." % [
		str(c.get("name", "")), str(opp.title), foe, ", toughened" if float(opp.hp_mult) > 1.0 else ""], 13, UIKit.MUTED))
	var row := UIKit.hbox(8)
	row.add_child(UIKit.lbl("Stake (gp, up to %d):" % cap, 14, UIKit.INK))
	var sp := UIKit.spin(1, cap, mini(cap, 10))
	row.add_child(sp)
	var b := UIKit.btn("Step into the pit", Callable(), "%s fights a bout for the stake" % str(c.get("name", "")))
	var check := func() -> void:
		var why := TownRules.bout_problem(Session.vengine, o, c, int(sp.value))
		b.disabled = why != ""
		b.tooltip_text = why if why != "" else "Win %d gp" % (int(sp.value) * 2)
	sp.value_changed.connect(func(_v): check.call())
	b.pressed.connect(func(): request_made.emit({"type": "pit_bout", "npc": nid, "stake": int(sp.value)}))
	check.call()
	row.add_child(b)
	ps.add_child(row)

## Tool training: pick a tool the character doesn't know; 25 gp and ten days.
func _train_section(o: Dictionary, c: Dictionary, nid: String) -> void:
	var ts := UIKit.section(self, "Tool training", "talk.train", true)
	ts.add_child(UIKit.lbl("Learn an artisan's tool or kit: %d gp and %d days of training (the days pass for the whole party)." % [TownRules.TRAIN_GP, TownRules.TRAIN_DAYS], 13, UIKit.MUTED))
	if c.is_empty():
		ts.add_child(UIKit.lbl("Pick one of your characters to train.", 13, UIKit.MUTED))
		return
	var tools := TownRules.trainable(c)
	if tools.is_empty():
		ts.add_child(UIKit.lbl("%s already knows every tool taught here." % str(c.get("name", "")), 13, UIKit.MUTED))
		return
	var row := UIKit.hbox(8)
	var picked := [str(tools[0])]
	var tr = c.get("training", {})
	if tr is Dictionary and str(tr.get("tool", "")) in tools:
		picked[0] = str(tr.tool)
		ts.add_child(UIKit.lbl("%d of %d days of %s done: training on finishes it, at no extra cost." % [int(tr.get("days", 0)), TownRules.TRAIN_DAYS, Crafting.tool_name(picked[0])], 13, UIKit.GOLD))
	var b := UIKit.btn("Train", Callable(), "")
	var check := func() -> void:
		var why := TownRules.train_problem(Session.vengine, o, c, picked[0])
		b.disabled = why != ""
		b.tooltip_text = why if why != "" else "%s learns %s" % [str(c.get("name", "")), Crafting.tool_name(picked[0])]
	var opt := UIKit.option(tools.map(func(t): return [t, Crafting.tool_name(t)]), picked[0], func(id): picked[0] = str(id); check.call())
	UIKit.expand(opt)
	row.add_child(opt)
	b.pressed.connect(func(): request_made.emit({"type": "npc_train", "npc": nid, "tool": picked[0]}))
	check.call()
	row.add_child(b)
	ts.add_child(row)

## Armory chat 28: the DMG's strongholds, chartered through a town's leader (Strongholds.hire).
func _hold_section(o: Dictionary, c: Dictionary, nid: String) -> void:
	var hs := UIKit.section(self, "🏰 Build a stronghold", "talk.hold", false)
	hs.name = "HoldSection"
	var ck := str(c.get("hold_charter", ""))
	if ck != "":
		hs.add_child(UIKit.lbl("%s holds a charter for a %s: pick its place with ⛏ Build › Found a Stronghold." % [str(c.get("name", "")), str(MapObjects.HOLD.KINDS[ck].name).to_lower()], 13, UIKit.GOLD))
	hs.add_child(UIKit.lbl("The builders' cost (paid when you found it, from the party's purses) covers the workers. Work goes a third as fast while nobody is on the site. Upkeep is paid daily from its treasury once staffed (DMG).", 12, UIKit.MUTED))
	for kind in MapObjects.HOLD.ORDER:
		var d: Dictionary = MapObjects.HOLD.KINDS[kind]
		var row := UIKit.hbox(8)
		var info := UIKit.vbox(0)
		UIKit.expand(info)
		info.add_child(UIKit.lbl("%s — %s gp, %d days" % [str(d.name), Inventory._thousands(int(d.gp)), int(d.days)], 14, UIKit.INK))
		info.add_child(UIKit.lbl("%s Upkeep %d gp a day (%d skilled, %d untrained)." % [str(d.desc), int(d.upkeep), int(d.skilled), int(d.untrained)], 12, UIKit.MUTED))
		row.add_child(info)
		var why := MapObjects.HOLD.hire_problem(Session.vengine, c, o, kind) if not c.is_empty() else "Pick one of your characters first."
		var b := UIKit.btn("Hire builders", func(): request_made.emit({"type": "hold_hire", "npc": nid, "kind": kind}), "A charter for a %s" % str(d.name).to_lower())
		b.name = "Hold_" + kind
		b.disabled = why != "" or ck == kind
		if why != "":
			b.tooltip_text = why
		row.add_child(b)
		hs.add_child(row)

## A quest's card: title, what the giver says (offers) or how it stands, and the reward.
func _card(q: Dictionary, offer: bool) -> VBoxContainer:
	var box := UIKit.vbox(4)
	var pc := UIKit.panel(box, Color("#221b2c"))
	add_child(pc)
	box.add_child(UIKit.lbl(str(q.get("title", "")), 16, UIKit.INK))
	var txt := str(q.get("intro", "")) if offer else Quests.progress_text(Session.vengine, q)
	if txt != "":
		var t := UIKit.rich(txt.replace("[", "[lb]").replace("[lb]b]", "[b]").replace("[lb]/b]", "[/b]") if offer else _esc(txt), true)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(t)
	if offer and str(q.get("goal", "")) != "":
		box.add_child(UIKit.lbl("Goal: " + str(q.goal), 13, UIKit.MUTED))
	var lvt := Quests.level_text(q, GameCalendar.party_level(Session.vengine) if Session.vengine != null else 0)
	if lvt != "":
		box.add_child(UIKit.lbl(lvt, 13, QuestPanel._level_colour(q)))
	box.add_child(UIKit.lbl("Reward: " + Quests.reward_text(q), 13, UIKit.GOLD))
	return box

static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")
