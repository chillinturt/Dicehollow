extends Node
## Combat lag benchmark. Loads a saved game (run with APPDATA pointed at a scratch copy of the user folder),
## opens the real battle screen, and plays TURNS turns of the fight with fixed dice: every creature's turn is
## run by the AI (as Auto Turn does for a PC), questions are answered "no". It times each request end to end
## (engine + broadcast + the screen's refresh), the frame after it (layout), hovering and the move preview,
## then the pieces of _broadcast and of the screen's refresh on their own, and idle frames.
## Prints FINGERPRINT: a hash of the state and the log after the run. The same save and seed must give the
## same fingerprint before and after any speed-up: the game played exactly the same.
## `-- <campaign name> [turns]` (default "My Adventure", 60). Prints "BENCH <name> ..." lines and BENCH DONE.

const SEED := 20261217
var b: Node
var rows := []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	OS.low_processor_usage_mode_sleep_usec = 0   # no sleeping between frames: a frame's wall time is its work
	var nm := args[0] if args.size() > 0 else "My Adventure"
	var turns := int(args[1]) if args.size() > 1 else 60
	# "check": every reused answer inside a read-only spell is worked out again and compared (EngineBase.memo_check).
	EngineBase.memo_check = args.has("check")
	Session.start_offline("You", 20, 12)
	Session.game_name = nm
	var t_open := Time.get_ticks_usec()
	Session.open_campaign(nm)
	rows.append(["open_campaign", (Time.get_ticks_usec() - t_open) / 1000.0])
	var t_scene := Time.get_ticks_usec()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	rows.append(["battle scene ready", (Time.get_ticks_usec() - t_scene) / 1000.0])
	for i in 5:
		await get_tree().process_frame
	var st: Dictionary = Session.state
	print("MAP %dx%d  combatants %d  objects %d  state bytes %d  in_combat %s  order %d  round %d" % [
		st.w, st.h, st.combatants.size(), MapObjects.list(st).size(), var_to_bytes(st).size(),
		str(st.in_combat), st.get("order", []).size(), int(st.get("round", 0))])
	var keys_cost := []
	for k in st:
		var tk := Time.get_ticks_usec()
		for r in 5:
			var _d = st[k].duplicate(true) if st[k] is Dictionary or st[k] is Array else st[k]
		keys_cost.append([(Time.get_ticks_usec() - tk) / 5000.0, k, var_to_bytes(st[k]).size()])
	keys_cost.sort()
	keys_cost.reverse()
	for kc in keys_cost.slice(0, 12):
		print("DUPKEY %-20s %.3f ms  %d bytes" % [kc[1], kc[0], kc[2]])
	var tsh := Time.get_ticks_usec()
	var _sd = Session.sheets.duplicate(true)
	print("DUPKEY sheets %.3f ms" % ((Time.get_ticks_usec() - tsh) / 1000.0))
	# Session's own AI timer is held off: the bench plays every turn itself, at once.
	Session._ai_busy = true
	Session._ai_hold = {}
	Dice.rng.seed = SEED
	Dice.rng.state = SEED
	seed(SEED)
	if not st.in_combat:
		var pc: Dictionary = {}
		for c in Session.engine.all_combatants():
			if c.kind == "pc" and Session.engine.alive(c):
				pc = c
				break
		for mid in ["goblin", "goblin", "goblin", "orc", "hobgoblin"]:
			Session.add_monster(mid, Session.engine._free_cell_near(pc.pos + Vector2i(5, 0)))
		Session.request({"type": "dm_start_combat"})
	var played := 0
	var guard := 0
	while played < turns and st.in_combat and guard < turns * 4:
		guard += 1
		var pf: Dictionary = st.get("pending_fix", {})
		if not pf.is_empty():
			_req("request fix_choice", {"type": "fix_choice", "id": pf.id, "use": false})
			continue
		var cur: Dictionary = Session.engine.current()
		var label := "turn %s" % cur.kind
		if cur.kind == "pc" or not Session._should_auto(cur):
			# A player's turn: the screen shows the reach, the pointer hovers a square, then Auto Turn.
			b.control_cid = cur.id
			_time("ui _refresh_highlights (reach)", func(): b._refresh_highlights(), 1)
			if b.move_reach != null:
				var cells: Array = b.move_reach.stop_cells()
				if not cells.is_empty():
					var to: Vector2i = cells[cells.size() / 3]
					_time("ui _preview_at (hover)", func(): b._preview_at(to), 1)
			await _req("request ai_turn (%s)" % cur.kind, {"type": "ai_turn", "cid": cur.id})
		else:
			var t0 := Time.get_ticks_usec()
			Session._run_ai_now()
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			rows.append(["ai turn (monster)", ms])
			if ms > 100:
				print("SLOW TURN %s %.1f ms" % [cur.name, ms])
			await _frame_after()
		played += 1
	print("PLAYED %d turns, round %d, in_combat %s" % [played, int(st.get("round", 0)), str(st.in_combat)])
	var fp_state := hash(var_to_bytes(_canon(st)))
	var fp_log := str(st.log).hash()
	print("FINGERPRINT state %d log %d" % [fp_state, fp_log])
	print("MEMO check %s, differences %d" % [str(EngineBase.memo_check), EngineBase.memo_bad])
	# The pieces of _broadcast on their own.
	var eng: CombatEngine = Session.engine
	_time("piece state.duplicate(true)", func(): Session.state.duplicate(true), 3)
	var cp: Dictionary = Session.state.duplicate(true)
	_time("piece state == copy", func(): return cp == Session.state, 3)
	_time("piece fix_any_manual", func(): eng.fix_any_manual(), 3)
	_time("piece settle_mounts+fliers", func(): eng.settle_mounts(); eng.settle_fliers(), 3)
	_time("piece MapObjects.notice", func(): MapObjects.notice(eng), 3)
	_time("piece _adventure_tick", func(): Session._adventure_tick([]), 3)
	_time("piece _quest_tick", func(): Session._quest_tick([]), 3)
	_time("piece Fog.update_seen", func(): Fog.update_seen(eng, []), 3)
	_time("piece _player_state", func(): Session._player_state(), 3)
	# The pieces of the screen's refresh.
	_time("ui _update_fog", func(): b._update_fog(), 3)
	_time("ui _sync_tokens", func(): b._sync_tokens([]), 3)
	for nmf in ["_refresh_initiative", "_refresh_card", "_refresh_hotbar", "_refresh_inspect", "_refresh_highlights"]:
		_time("ui_part " + nmf, Callable(b, nmf), 3)
	_time("ui _refresh_ui", func(): b._refresh_ui(), 3)
	_time("ui _on_state([])", func(): b._on_state([]), 3)
	_time("broadcast([]) whole", func(): Session._broadcast([]), 3)
	# Floors: what the language and the rules cost at the least (for the report on how far this can go).
	var cur0: Dictionary = eng.current()
	var all0: Array = eng.all_combatants()
	_time("floor 100k empty calls", func():
		for i in 100000:
			_nothing(), 3)
	_time("floor 100k eng.alive(c)", func():
		for i in 100000:
			eng.alive(cur0), 3)
	_time("floor alive() over every creature", func():
		for o in all0:
			eng.alive(o), 20)
	_time("floor 100k dict reads c.hp", func():
		var t := 0
		for i in 100000:
			t += int(cur0.hp), 3)
	_time("floor get_actions(current creature)", func(): eng.get_actions(cur0), 5)
	_time("floor undo copy (_state_copy)", func(): Session._state_copy(), 5)
	_time("floor state.duplicate(true)", func(): Session.state.duplicate(true), 3)
	await _frames("frame idle", 30, false)
	await _frames("frame map redraw", 30, true)
	print("---- SUMMARY (ms)")
	var agg := {}
	var order := []
	for r in rows:
		if not agg.has(r[0]):
			agg[r[0]] = []
			order.append(r[0])
		agg[r[0]].append(r[1])
	for k in order:
		var a: Array = agg[k]
		var s := 0.0
		for v in a:
			s += v
		var srt := a.duplicate()
		srt.sort()
		print("BENCH %-38s n=%3d avg %9.2f  med %8.2f  max %9.2f  total %9.1f" % [k, a.size(), s / a.size(), srt[srt.size() / 2], a.max(), s])
	print("BENCH DONE")
	get_tree().quit()

## The state without what differs from run to run for reasons other than play (none expected; kept for safety).
func _canon(st: Dictionary) -> Dictionary:
	var c := st.duplicate(true)
	c.erase("undo")
	return c

func _req(label: String, req: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	Session.request(req)
	rows.append([label, (Time.get_ticks_usec() - t0) / 1000.0])
	await _frame_after()

## The frame after a change: the screen lays out and draws what the refresh built. (A headless run would sleep up to
## 6.9 ms a frame: _ready turns that off, so wall time is the frame's work.)
func _frame_after() -> void:
	var t0 := Time.get_ticks_usec()
	await get_tree().process_frame
	rows.append(["frame after a change", (Time.get_ticks_usec() - t0) / 1000.0])

func _nothing() -> void:
	pass

func _time(label: String, f: Callable, n: int) -> void:
	for i in n:
		var t0 := Time.get_ticks_usec()
		f.call()
		rows.append([label, (Time.get_ticks_usec() - t0) / 1000.0])

func _frames(label: String, n: int, redraw: bool) -> void:
	await get_tree().process_frame
	for i in n:
		if redraw:
			b.stage.map_view.queue_redraw()
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		rows.append([label, (Time.get_ticks_usec() - t0) / 1000.0])
