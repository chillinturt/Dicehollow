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
	var k := hash([o, rel, c.get("inventory", []), c.get("pos", null), Session.vstate.get("quest_npc", {}).get(nid, {})])
	if k == _key and not force:
		return
	_key = k
	UIKit.clear(self)
	if o.is_empty():
		add_child(UIKit.lbl("They're gone.", 15, UIKit.MUTED))
		return
	var board := str(o.get("k", "")) == "board"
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
	var eng: CombatEngine = Session.vengine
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
	if hand.is_empty() and offers.is_empty() and going.is_empty():
		var nothing := "No new notices for now." if board else "\"Nothing I need from you right now. Safe travels.\""
		if Adventure.on(Session.vstate) and str(Quests.ROLES.get(str(o.get("role", "")), {}).get("gives", "")) != "":
			nothing += " Come back after a long rest."
		add_child(UIKit.lbl(nothing, 14, UIKit.MUTED))
	if c.is_empty():
		add_child(UIKit.lbl("Select one of your characters standing next to them to take on or hand in work.", 12, UIKit.MUTED))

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
	box.add_child(UIKit.lbl("Reward: " + Quests.reward_text(q), 13, UIKit.GOLD))
	return box

static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")
