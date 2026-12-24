extends Node
## Networking and the authoritative game state. The DM hosts (server, peer 1); players join over ENet.
## Every request goes through `request()`; the server validates it, runs the CombatEngine and broadcasts
## the whole state plus a list of visual events to every peer.

signal state_changed(events: Array)
signal players_changed
signal chat_received(text: String)
signal status(text: String)
signal portrait_arrived(key: String)
signal bg_arrived(key: String)
## A map picture is downloading (0..1); 1.0 when it's complete.
signal bg_progress(key: String, frac: float)
signal session_ended(reason: String)
signal sheets_changed
signal scenes_changed                                       # server: the scene book changed
signal scene_view_arrived(view: Dictionary, shown: bool)    # a picture of a scene to look at (see scene_view)
signal campaign_saved(ok: bool)                             # server: the game was written to disk (or couldn't be)
signal roster_changed                                       # server: a character came in from, or left for, the away list
signal joined                                               # player: the DM's game took us in (see "joining")
signal join_failed(reason: String)                          # player: the join didn't work, and why
signal net_info_changed                                     # host: how players can reach this game changed (UPnP)
signal handouts_changed                                     # this screen's handouts changed (my_handouts)
signal handout_shown(h: Dictionary)                         # a handout to pop up now
signal notes_changed                                        # server: handouts, the journal or scene notes changed
signal pinged(cell: Vector2i, who: String, color: String)   # someone pinged a square on the map
signal ruler_shared(peer: int, from: Vector2i, to: Vector2i, who: String, color: String)   # someone else is measuring (from = (-1, -1): done)
signal world_map_arrived(view: Dictionary)                  # the world map's data came (see request_world_map)

const DEFAULT_PORT := 7777
const AI_DELAY := 0.7
## Players must run the same build as the DM: the state format and RPCs change between releases.
var VERSION: String = str(ProjectSettings.get_setting("application/config/version", "dev"))

var role := ""            # "dm", "player" or "" (not in a game)
var my_name := ""
var game_name := ""
var state: Dictionary = {}
var engine: CombatEngine
var ai: CombatAI
var players := {}         # peer_id -> {"name", "cids": []}
var auto_monsters := true
## Admin mode in a solo adventure (the screen sets it): the host gets the DM's powers back. Off, the host
## plays the party and pays for gear changes in a fight like any player (see dm_free).
var admin_mode := false
var _ai_busy := false
var _in_handle := false
var _fix_snap: Dictionary = {}     # the state before the request being resolved (see _fix_begin)
var _fix_rng: Dictionary = {}      # and the dice that go with it
var _fix_gseed := 0
var _fix_answers: Array = []
var _fix_mutes: Dictionary = {}    # "stop asking" answers of this request (see EngineBase.fix_mutes)
var _fix_redo: Callable
var _fix_replaying := false
var _pending_character: Dictionary = {}
var _pending_extras: Array = []       # more characters to bring (a friend's, played from this machine), if the DM allows it
## The most characters one player (one machine) may bring into a game: their own and up to MAX_CHARS - 1 more.
const MAX_CHARS := 6
## This window is the table's screen (the DM's 📺 pop-out, see "table view"): it joined with no character and
## shows what the whole party sees. Its player name, and the command-line switch that starts one.
var watching := false
const WATCH_NAME := "📺 Table view"
const WATCH_ARG := "--dicehollow-watch"
var last_end_reason := ""  # why the last game ended (shown on the main menu)
## How the last game ended for this player: "drop" (the connection went: the main menu offers Rejoin),
## "kicked" (the DM removed us, or turned us away) or "" (we left ourselves).
var last_end_kind := ""
## Joining (see "joining"): the last join's details {ip, port, name, password, char, extra}, kept for Rejoin.
var last_join: Dictionary = {}
var joining := false
var _kick_reason := ""
var _join_deadline: Timer
const JOIN_TIMEOUT := 15.0
## Tests set this false so a join doesn't overwrite the player's remembered address and name.
var remember_join := true
## Tests set this true to enable the "zz_fault" request (a deliberate script error; see _roll_back).
var debug_faults := false
## Host: the game's password ("" = none; saved with the game, never sent to players) and who the DM has
## barred until the game closes, by player name and by character id.
var game_password := ""
var barred := {"names": {}, "ids": {}}
## Host: how players reach this game (see "opening the port"): {port, upnp, why, public, local}.
var net_info: Dictionary = {}
## Character sheets of the PCs in the game (cid -> character dictionary without its history), kept in
## sync on every peer so party members can read each other's sheets and level plans.
var sheets := {}
## The scene book (server only; see "scenes" below): id -> {"id", "name", "shown", "map", "live"}.
var scenes := {}
var scene_order: Array = []
var active_scene := ""
var campaign_name := ""   # the game the book is saved under ("" = not saved)
var _scene_seq := 0
## The campaign roster (server only; see "campaign roster" below): every player character that has been in
## this game, by character id -> {"id", "sheet", "c", "player", "scene", "companions", "rest_due"}.
var roster := {}
## Set before open_campaign (the host screen's tick box): each character gets a long rest as it comes back.
var start_rested := false
## Autosave (see "saving the game"): every AUTOSAVE_SECONDS while something has changed, and after each fight.
const AUTOSAVE_SECONDS := 60.0
var autosave_on := true
var last_save := {"t": 0, "ok": true, "error": ""}   # when the game was last written, and why not if it failed
var _save_dirty := false
var _save_timer: Timer
var _was_fighting := false
## Backstage editing (server only; see "backstage" below): the scene the DM is working on away from the party.
var edit_scene := ""
var _edit: Dictionary = {}     # {"state", "engine", "ai"} of that scene
var _live: Dictionary = {}     # the live game, set aside while a backstage request runs
var _backstage := false        # true while `state` / `engine` are the backstage scene's
var _edit_events: Variant = null
## What this screen shows: the backstage scene while the DM edits one, otherwise the live game.
var vstate: Dictionary:
	get:
		return _edit.state if not _edit.is_empty() else state
var vengine: CombatEngine:
	get:
		return _edit.engine if not _edit.is_empty() else engine

## Notices script errors while a request (or a join) is being handled, so it can be rolled back (_guarded,
## _roll_back) instead of leaving the game half changed. GDScript has no try/catch: an error ends the function
## it happens in and the caller carries on, so this is how the host finds out.
class ErrorWatch extends Logger:
	var hits := 0
	var armed := 0
	var last := ""

	func begin() -> void:
		hits = 0
		last = ""
		armed += 1

	func end() -> int:
		armed = maxi(0, armed - 1)
		return hits

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if armed > 0 and error_type == ERROR_TYPE_SCRIPT and OS.get_thread_caller_id() == OS.get_main_thread_id():
			hits += 1
			if last == "":
				last = "%s at %s:%d" % [rationale if rationale != "" else code, file.get_file(), line]

	func _log_message(_message: String, _error: bool) -> void:
		pass

var _errors: ErrorWatch

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_authenticating.connect(_on_peer_authenticating)
	multiplayer.peer_authentication_failed.connect(_on_peer_auth_failed)
	_set_state(EngineBase.new_state(24, 16))
	_save_timer = Timer.new()
	_save_timer.wait_time = AUTOSAVE_SECONDS
	_save_timer.timeout.connect(_autosave)
	add_child(_save_timer)
	_save_timer.start()
	_join_deadline = Timer.new()
	_join_deadline.one_shot = true
	_join_deadline.timeout.connect(_on_join_timeout)
	add_child(_join_deadline)
	_errors = ErrorWatch.new()
	OS.add_logger(_errors)
	# A test scene never touches the player's remembered join details or premade ids.
	if Array(OS.get_cmdline_args()).any(func(a): return str(a).begins_with("res://tests/")):
		remember_join = false

func _on_connection_failed() -> void:
	if joining:
		_fail_join("Couldn't reach %s. Check the address and port, that the DM is hosting right now, and that the DM's router lets players in (see \"Players outside your home\" on the DM's Party tab)." % _join_where())
		return
	status.emit("Connection failed.")
	_reset()

func _on_server_disconnected() -> void:
	if joining:
		_fail_join(_kick_reason if _kick_reason != "" else "The DM's game closed the connection before you got in.")
		return
	if _kick_reason != "":
		last_end_kind = "kicked"
		session_ended.emit(_kick_reason)
	else:
		last_end_kind = "drop"
		session_ended.emit("Lost the connection to the DM's game (the DM left, or the network dropped).")
	_reset()

func _set_state(st: Dictionary) -> void:
	state = st
	Inventory.firearms_on = bool(st.get("firearms", false))
	Inventory.CS.random_curses_on = bool(st.get("random_curses", false))
	Inventory.identify_on = bool(st.get("unknown_items", true))
	Inventory.maps_on = bool(st.get("shop_maps", true))
	engine = CombatEngine.new(state)
	engine.init_defer = true   # Guidance on initiative is asked once the order is set (see _init_offer_next)
	ai = CombatAI.new(engine)
	# A new game or map: the undo steps belonged to the old one.
	if is_server():
		_undo = []
		_undo_open = {}

func my_peer() -> int:
	return multiplayer.get_unique_id()

func is_server() -> bool:
	return multiplayer.is_server()

func is_dm() -> bool:
	return role == "dm"

## Whether `peer` handles gear with the DM's free hand (no turn, reach or action costs, stock and attunement
## rules waived): the DM, except in Adventure mode, where the host plays the party unless Admin mode is on.
func dm_free(peer: int) -> bool:
	return peer == 1 and (not Adventure.on(state) or admin_mode)

# ================================================================ lifecycle

## Host a game. `password` ("" = none) is asked of everyone who joins; `upnp` asks the router to open the port.
func host(dm_name: String, gname: String, port := DEFAULT_PORT, map_w := 24, map_h := 16, password := "", upnp := false) -> Error:
	var peer = ENetMultiplayerPeer.new()
	var err = peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		status.emit("Could not host on port %d (error %d). Another program (or another Dicehollow) may be using it: try another port." % [port, err])
		return err
	multiplayer.multiplayer_peer = peer
	# Players say who they are, which version they run and the password before they see anything of the game.
	multiplayer.auth_callback = _auth_server
	multiplayer.auth_timeout = AUTH_SECONDS
	role = "dm"
	my_name = dm_name
	game_name = gname
	game_password = password.strip_edges()
	barred = {"names": {}, "ids": {}}
	players = {1: {"name": dm_name + " (DM)", "cids": []}}
	_clear_scenes()
	_set_state(EngineBase.new_state(map_w, map_h))
	state.name = gname
	state.advancement = "milestone"
	_default_spawns()
	net_info = {"port": port, "upnp": "off", "why": "", "public": "", "local": local_addresses()}
	status.emit("Hosting \"%s\" on port %d.%s" % [gname, port, " Players need the password." if game_password != "" else ""])
	if upnp:
		open_port(port)
	return OK

func start_offline(dm_name: String, map_w := 24, map_h := 16) -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	multiplayer.auth_callback = Callable()
	role = "dm"
	my_name = dm_name
	game_name = "Solo Session"
	game_password = ""
	players = {1: {"name": dm_name + " (DM)", "cids": []}}
	_clear_scenes()
	_set_state(EngineBase.new_state(map_w, map_h))
	state.name = game_name
	state.advancement = "milestone"
	_default_spawns()

## Join a DM's game. Nothing changes on screen until it works: `joined` when the DM's game has taken the
## character in, or `join_failed` with the reason (no answer, wrong password, another version, barred...).
## `extra`: more characters (one sheet, or an Array of up to MAX_CHARS - 1), brought along only if the DM allows
## it: a player at one laptop can bring their friend's character too and play both.
func join(ip: String, port: int, player_name: String, character: Dictionary, password := "", extra: Variant = {}) -> Error:
	if joining:
		cancel_join()
	ip = ip.strip_edges()
	var peer = ENetMultiplayerPeer.new()
	var err = peer.create_client(ip, port)
	if err != OK:
		var why := "Couldn't start connecting to %s:%d (error %d). Check the address." % [ip, port, err]
		status.emit(why)
		join_failed.emit(why)
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.auth_callback = _auth_client
	multiplayer.auth_timeout = AUTH_SECONDS
	role = "player"
	my_name = clean_player_name(player_name)
	_kick_reason = ""
	last_end_kind = ""
	_pending_character = _with_id(character)
	_pending_extras = []
	var ex_ids: PackedStringArray = []
	var ex_names: PackedStringArray = []
	for e in extras_list(extra):
		var ex := _with_id(e)
		if str(ex.id) == str(_pending_character.id) or str(ex.id) in ex_ids or _pending_extras.size() >= MAX_CHARS - 1:
			continue
		_pending_extras.append(ex)
		ex_ids.append(str(ex.id))
		ex_names.append(str(e.get("name", "")).replace("|", "/"))
	last_join = {"ip": ip, "port": port, "name": player_name, "password": password,
		"char": str(_pending_character.get("id", "")), "char_name": str(character.get("name", "")),
		"extra": "|".join(ex_ids), "extra_name": "|".join(ex_names)}
	joining = true
	_join_deadline.start(JOIN_TIMEOUT)
	status.emit("Connecting to %s:%d…" % [ip, port])
	return OK

## The extra characters of a join as a list of sheets: `extra` may be one sheet (as older callers pass), an Array
## of them, or anything else from a player's machine (nothing that isn't a sheet-like Dictionary survives).
static func extras_list(extra: Variant) -> Array:
	var out: Array = []
	if extra is Dictionary:
		if not extra.is_empty():
			out.append(extra)
	elif extra is Array:
		for e in extra:
			if e is Dictionary and not e.is_empty():
				out.append(e)
	return out

## Whether players may bring more than their own character (Party tab: on unless the DM switches it off).
func allow_extra() -> bool:
	return bool(state.get("allow_extra", true))

## A character to send: a premade (no id) gets the id this machine always uses for it, so the DM's game
## knows it again after a dropped connection or next session.
func _with_id(character: Dictionary) -> Dictionary:
	var ch := character.duplicate(true)
	if str(ch.get("id", "")) == "":
		ch.id = premade_id(str(ch.get("name", "")))
	return Progression.strip_history(ch)

## Stop a join that hasn't worked yet (the menu's Cancel).
func cancel_join() -> void:
	if not joining:
		return
	joining = false
	_join_deadline.stop()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_reset()

func _on_join_timeout() -> void:
	if joining:
		_fail_join("No answer from %s after %d seconds. Check the address and port, that the DM is hosting right now, and that the DM's router lets players in." % [_join_where(), int(JOIN_TIMEOUT)])

func _join_where() -> String:
	return "%s:%d" % [str(last_join.get("ip", "?")), int(last_join.get("port", DEFAULT_PORT))]

## The join didn't work: back to no game, and the menu says why.
func _fail_join(why: String) -> void:
	joining = false
	_join_deadline.stop()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_reset()
	status.emit(why)
	join_failed.emit(why)

func leave() -> void:
	if is_dm() and is_server():
		_save_campaign()
	joining = false
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	last_end_kind = ""
	_reset()

func _reset() -> void:
	if role == "dm":
		close_port()
		close_table_view(true)
	_watch_ok = {}
	_watch_token = ""
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	multiplayer.auth_callback = Callable()
	role = ""
	players = {}
	sheets = {}
	game_password = ""
	barred = {"names": {}, "ids": {}}
	# A picture half downloaded (or half sent) when the game ends starts again next time.
	_bg_in = {}
	_bg_out = []
	_clear_scenes()
	_set_state(EngineBase.new_state(24, 16))

## The DM closing the window keeps the scene book (and gives the router its port back).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and role == "dm" and is_server():
		_save_campaign()
		close_port()
		close_table_view(true)

func _default_spawns() -> void:
	var sp: Array = []
	for i in 6:
		sp.append(Vector2i(2 + (i % 2), 4 + i))
	state.spawns = sp

func _on_connected() -> void:
	status.emit("Connected! Sending your character…")
	if watching:
		_rpc_watch.rpc_id(1, VERSION)
		return
	var ch := _pending_character
	var ex_portraits: Array = []
	for ex in _pending_extras:
		ex_portraits.append(CharacterStore.get_portrait_bytes(str(ex.get("portrait", ""))))
	_rpc_register.rpc_id(1, my_name, ch, CharacterStore.get_portrait_bytes(str(ch.get("portrait", ""))), VERSION,
		_pending_extras, ex_portraits)

func _on_peer_connected(id: int) -> void:
	if is_server():
		# Send existing portraits & state to the newcomer (who has already passed the door: see "joining").
		for k in CharacterStore.portrait_bytes:
			_rpc_portrait.rpc_id(id, k, CharacterStore.portrait_bytes[k])
		if state.get("bg", "") != "":
			_offer_bg(str(state.bg), id)
		_spec_have.erase(id)
		_share_spec(id)
		_rpc_state.rpc_id(id, _player_state(), [])
		_rpc_sheets.rpc_id(id, sheets)
		_rpc_players.rpc_id(id, players)

func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	_spec_have.erase(id)
	_watch_ok.erase(id)
	if players.has(id) and players[id].get("watch", false):
		players.erase(id)
		_rpc_players.rpc(players)
		players_changed.emit()
		status.emit("📺 The table view closed.")
		return
	if not players.has(id):
		return   # turned away at the door, or gone before bringing a character: nothing to tidy up
	var name: String = players.get(id, {}).get("name", "A player")
	for c in engine.all_combatants():
		if c.owner == id:
			c.owner = 1
			c.orphan = true  # handed back if the same character reconnects
	players.erase(id)
	engine.log_line("%s left the game. The DM now controls their character." % name)
	_broadcast([])
	_rpc_players.rpc(players)
	players_changed.emit()
	_save_campaign()   # a player gone is a good moment: what they did is safe whatever happens next

# ================================================================ joining
# A player's machine connects, then says who it is before it sees anything of the game (Godot's
# authentication step): its version, the game's password and the player's name and character ids. The host
# answers yes (auth_refusal is "") or no with the reason, which the player's menu shows. Only then is the
# connection a real one: the newcomer gets the state, and registers its character (_register), once per
# connection, with more characters (up to MAX_CHARS) unless the DM switched off "Players may bring more than one character".

const MAX_PLAYERS := 12
const AUTH_SECONDS := 10.0
const NAME_MAX := 24
## The most a character sheet may weigh when it arrives (a real one is a few kilobytes).
const SHEET_MAX_BYTES := 512 * 1024

func _on_peer_authenticating(id: int) -> void:
	if is_server() or id != 1:
		return
	multiplayer.send_auth(1, var_to_bytes({"v": VERSION, "pw": str(last_join.get("password", "")), "name": my_name,
		"ids": [str(_pending_character.get("id", ""))] + _pending_extras.map(func(e): return str(e.get("id", ""))),
		"watch": watching, "token": str(last_join.get("token", ""))}))

func _on_peer_auth_failed(id: int) -> void:
	if not is_server() and id == 1 and joining:
		_fail_join(_kick_reason if _kick_reason != "" else "The DM's game didn't let you in. Do you both run the same Dicehollow release (yours is %s)?" % VERSION)

## Player: the host's answer at the door.
func _auth_client(id: int, data: PackedByteArray) -> void:
	var d = bytes_to_var(data) if data.size() <= 4096 else null
	if not d is Dictionary:
		_fail_join("The DM's game answered with something this version doesn't understand. Do you both run the same Dicehollow release (yours is %s)?" % VERSION)
		return
	if bool(d.get("ok", false)):
		multiplayer.complete_auth(id)
		status.emit("The DM's game let you in. Sending your character…")
	else:
		_kick_reason = str(d.get("why", "The DM's game turned you away."))
		_fail_join(_kick_reason)

## Host: someone at the door.
func _auth_server(peer: int, data: PackedByteArray) -> void:
	var d = bytes_to_var(data) if data.size() <= 4096 else null
	var why := auth_refusal(d)
	# The DM's own table view (see "table view"): its token instead of the password.
	if d is Dictionary and bool(d.get("watch", false)):
		why = "" if _watch_token != "" and str(d.get("token", "")) == _watch_token and str(d.get("v", "")) == VERSION else "The table view couldn't join this game."
		if why == "":
			_watch_ok[peer] = true
	if why == "":
		multiplayer.send_auth(peer, var_to_bytes({"ok": true}))
		multiplayer.complete_auth(peer)
		return
	multiplayer.send_auth(peer, var_to_bytes({"ok": false, "why": why}))
	var who := clean_player_name(str(d.get("name", ""))) if d is Dictionary else "Someone"
	status.emit("%s couldn't join: %s" % [who, why])
	_drop_pending(peer)

func _drop_pending(peer: int) -> void:
	await get_tree().create_timer(0.5).timeout
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer and multiplayer.has_method("disconnect_peer"):
		multiplayer.disconnect_peer(peer)

## Why someone at the door can't come in ("" = they can). `d` is what their machine sent (anything at all).
func auth_refusal(d) -> String:
	if not d is Dictionary or not d.has("v"):
		return "Your Dicehollow is older than the DM's (%s). Download the same release as the DM." % VERSION
	if str(d.v) != VERSION:
		return "Version mismatch: the DM runs Dicehollow %s but you run %s. Download the same release as the DM." % [VERSION, str(d.v).left(20)]
	var ids = d.get("ids", [])
	if is_barred(str(d.get("name", "")), ids if ids is Array else []):
		return "The DM has barred you from this game until it closes."
	if game_password != "" and str(d.get("pw", "")) != game_password:
		return "This game has a password: ask the DM for it." if str(d.get("pw", "")) == "" else "Wrong password. Check it with the DM."
	return ""

## A player's name as the game shows it: no BBCode, no line breaks, at most NAME_MAX letters.
static func clean_player_name(s: String) -> String:
	var out := s.replace("[", "(").replace("]", ")").replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(NAME_MAX).strip_edges()
	return out if out != "" else "Player"

## The same name as someone already here gets a number: "Sam (2)".
func _unique_player_name(nm: String, peer: int) -> String:
	var taken := {}
	for pid in players:
		if int(pid) != peer:
			taken[str(players[pid].name).to_lower()] = true
	if not taken.has(nm.to_lower()):
		return nm
	var n := 2
	while taken.has(("%s (%d)" % [nm, n]).to_lower()):
		n += 1
	return "%s (%d)" % [nm, n]

func is_barred(nm: String, ids: Array) -> bool:
	if barred.names.has(clean_player_name(nm).to_lower()):
		return true
	for id in ids:
		if str(id) != "" and barred.ids.has(str(id)):
			return true
	return false

## Can the game take this character sheet? Checks the parts the game builds a character from, so a damaged or
## hand-made file is turned away with a message instead of breaking the table.
static func sheet_ok(ch) -> bool:
	if not ch is Dictionary or ch.is_empty() or var_to_bytes(ch).size() > SHEET_MAX_BYTES:
		return false
	if not ch.get("name", null) is String or str(ch.name).strip_edges() == "" or str(ch.name).length() > 80:
		return false
	if not ch.get("id", "") is String or not ch.get("race", "") is String:
		return false
	var cls = ch.get("classes", null)
	if not cls is Array or cls.is_empty():
		return false
	var total := 0
	for k in cls:
		if not k is Dictionary or not k.get("id", null) is String or Data.cls(str(k.id)).is_empty():
			return false
		var lv = k.get("level", null)
		if not (lv is int or lv is float) or int(lv) < 1 or int(lv) > 20:
			return false
		total += int(lv)
	if total > 20:
		return false
	for key in ["base_scores", "spells", "equipment", "choices", "coins"]:
		if ch.has(key) and not ch[key] is Dictionary:
			return false
	for key in ["feats", "skills", "inventory", "asi", "spellbook", "expertise", "languages"]:
		if ch.has(key) and not ch[key] is Array:
			return false
	return true

@rpc("any_peer", "reliable")
func _rpc_register(player_name: String, ch: Dictionary, portrait: PackedByteArray, version := "", extra: Variant = {}, extra_portrait: Variant = PackedByteArray()) -> void:
	if is_server():
		_register(multiplayer.get_remote_sender_id(), player_name, ch, portrait, version, extra, extra_portrait)

## Server: a player (past the door) brings their character in, and perhaps more (a friend's, played from the same
## machine): `extra` is one sheet or an Array of them, `extra_portrait` its portrait or an Array lined up with them.
## Returns "" when they are in, otherwise what went wrong: "version", "already", "sheet" or "barred".
func _register(peer: int, player_name: String, ch: Dictionary, portrait: PackedByteArray, version := "", extra: Variant = {}, extra_portrait: Variant = PackedByteArray()) -> String:
	if version != VERSION:
		_refuse(peer, "Version mismatch: the DM runs Dicehollow %s but you run %s. Download the same release as the DM." % [VERSION, version if version != "" else "an older build"])
		status.emit("%s tried to join with Dicehollow %s (you run %s) and was turned away." % [clean_player_name(player_name), version if version != "" else "an older build", VERSION])
		return "version"
	if players.has(peer):
		# One registration per connection: more characters come with the first, when the DM allows it.
		_tell(peer, "You're already in the game. To bring a different character, leave and join again.")
		return "already"
	var nm := _unique_player_name(clean_player_name(player_name), peer)
	if not sheet_ok(ch):
		_refuse(peer, "The DM's game couldn't read your character sheet. Open it in Characters, save it, and try again.")
		status.emit("%s's character sheet couldn't be read, so they were turned away." % nm)
		return "sheet"
	var extras: Array = extras_list(extra)
	var ex_portraits: Array = []
	if extra_portrait is Array:
		ex_portraits = extra_portrait
	elif extra_portrait is PackedByteArray:
		ex_portraits = [extra_portrait]
	var ids: Array = [str(ch.get("id", ""))]
	for e in extras.slice(0, MAX_CHARS - 1):
		ids.append(str(e.get("id", "")))
	if is_barred(nm, ids):
		_refuse(peer, "The DM has barred you from this game until it closes.")
		return "barred"
	ch = _clean_sheet(ch, portrait)
	players[peer] = {"name": nm, "cids": []}
	if not _guarded(func(): players[peer].cids.append(_join_character(ch, peer, nm))):
		players.erase(peer)
		_refuse(peer, "The DM's game couldn't use your character sheet. Open it in Characters, save it, and try again.")
		status.emit("%s's character sheet broke something, so they were turned away (nothing in the game changed)." % nm)
		return "sheet"
	var brought := {str(ch.get("id", "")): true}
	for i in extras.size():
		var e: Dictionary = extras[i]
		var ex_name := str(e.get("name", "your other character")).replace("[", "(")
		if not allow_extra():
			_tell(peer, "The DM lets each player bring one character, so %s stayed behind." % ex_name)
			continue
		if players[peer].cids.size() >= MAX_CHARS:
			_tell(peer, "A player can bring at most %d characters, so %s stayed behind." % [MAX_CHARS, ex_name])
			continue
		if not sheet_ok(e) or brought.has(str(e.get("id", ""))):
			_tell(peer, "The DM's game couldn't read %s's sheet, so they stayed behind." % ex_name)
			continue
		var pb = ex_portraits[i] if i < ex_portraits.size() else PackedByteArray()
		var ex := _clean_sheet(e, pb if pb is PackedByteArray else PackedByteArray())
		brought[str(e.get("id", ""))] = true
		if not _guarded(func(): players[peer].cids.append(_join_character(ex, peer, nm))):
			_tell(peer, "The DM's game couldn't use %s's sheet, so they stayed behind." % ex_name)
	_rpc_players.rpc(players)
	players_changed.emit()
	_broadcast([])
	_broadcast_sheets()
	if peer != 1 and multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_welcome.rpc_id(peer)
		# What they missed or were part of: whispers to them, and the handouts they have been shown.
		_send_whispers(peer)
		_push_handouts("", peer)
	return ""

## A sheet as it enters the game: a name that can't carry BBCode, and its portrait only if it is a real PNG
## within the size limit (shared with everyone then; otherwise the token goes without).
func _clean_sheet(ch: Dictionary, portrait: PackedByteArray) -> Dictionary:
	ch = ch.duplicate(true)
	ch.name = str(ch.name).replace("[", "(").replace("]", ")").strip_edges()
	var key := str(ch.get("portrait", ""))
	if key == "":
		return ch
	if CharacterStore.portrait_bytes.has(key) and portrait.is_empty():
		return ch
	if not CharacterStore.valid_portrait_key(key) or portrait.is_empty() or portrait.size() > PORTRAIT_MAX_BYTES \
			or Image.new().load_png_from_buffer(portrait) != OK:
		ch.portrait = ""
		return ch
	CharacterStore.register_portrait(key, portrait)
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_portrait.rpc(key, portrait)
	return ch

## Turn a player away with a reason their menu shows.
func _refuse(peer: int, why: String) -> void:
	if peer != 1 and multiplayer.multiplayer_peer is ENetMultiplayerPeer and peer in multiplayer.get_peers():
		_rpc_kicked.rpc_id(peer, why)
		_disconnect_later(peer)

## Player: the DM's game has taken our character in.
@rpc("authority", "reliable")
func _rpc_welcome() -> void:
	if not joining:
		return
	joining = false
	_join_deadline.stop()
	if remember_join:
		save_join_settings(last_join)
	status.emit("")
	joined.emit()

# ================================================================ table view (the DM's 📺 pop-out)
# The DM's own screen keeps their secrets; a second Dicehollow window shows the table only what the party sees, to
# drag onto a TV (a second monitor over HDMI). It is another copy of the game, started by the host with WATCH_ARG,
# that joins this game on this machine with no character of its own (the party list shows it as WATCH_NAME) and
# draws the whole party's view. It comes to the door with a one-time token instead of the game's password, and it
# closes itself when the game ends or the DM's window closes.

var _watch_token := ""
var _watch_pid := 0
var _watch_ok := {}     # host: peers that came to the door with the token

## Host: open the table view window. Returns "" when it started, otherwise why it couldn't.
func pop_out_table_view() -> String:
	if not is_server() or role != "dm" or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return "The table view needs a hosted game (Host a Game on the main menu), not a solo one."
	if table_view_open():
		return "The table view is already open: look for its window (it may be behind this one, or on the other screen)."
	if _watch_token == "":
		_watch_token = "%08x%08x" % [randi(), randi()]
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", WATCH_ARG, "127.0.0.1:%d" % int(net_info.get("port", DEFAULT_PORT)), _watch_token])
	_watch_pid = OS.create_process(OS.get_executable_path(), args)
	if _watch_pid <= 0:
		_watch_pid = 0
		return "Couldn't start a second Dicehollow window."
	status.emit("📺 Opening the table view: drag its window onto the TV, then double-click its title bar or press F11 to fill the screen.")
	return ""

## Host: whether the table view window is running (it may still be connecting).
func table_view_open() -> bool:
	if _watch_pid > 0 and OS.is_process_running(_watch_pid):
		return true
	return players.values().any(func(p): return p.get("watch", false))

## Host: close the table view window. It is told the game is over for it and closes itself; `now` (this window is
## closing, or the game is ending) also ends its process at once, as nothing here will be left to tell it.
func close_table_view(now := false) -> void:
	var gone := false
	for pid in players.keys():
		if not players[pid].get("watch", false):
			continue
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer \
				and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			multiplayer.multiplayer_peer.disconnect_peer(int(pid))
		players.erase(pid)
		gone = true
	if gone and not now and is_server():
		_rpc_players.rpc(players)
		players_changed.emit()
	var pid := _watch_pid
	_watch_pid = 0
	if pid <= 0 or not OS.is_process_running(pid):
		return
	if now:
		OS.kill(pid)
		return
	# A window that hasn't closed itself a few seconds on (stuck, or still connecting) is closed for it.
	get_tree().create_timer(5.0).timeout.connect(func():
		if OS.is_process_running(pid):
			OS.kill(pid))

## The table view's own copy, at start-up: the command line asked for it (WATCH_ARG address token). True when it did.
func start_watch_from_args() -> bool:
	var a: Array = Array(OS.get_cmdline_user_args())
	var i := a.find(WATCH_ARG)
	if i < 0 or i + 2 >= a.size():
		return false
	var at: PackedStringArray = str(a[i + 1]).rsplit(":", true, 1)
	watching = true
	remember_join = false
	AudioServer.set_bus_mute(0, true)   # the DM's window plays the sound: two would echo
	get_window().title = "Dicehollow: table view"
	join(at[0], int(at[1]) if at.size() > 1 else DEFAULT_PORT, WATCH_NAME, {}, "")
	last_join.token = str(a[i + 2])
	# Nothing to show once the game is over (or it never let us in): the window closes by itself.
	var bye := func(_why): get_tree().create_timer(3.0).timeout.connect(func(): get_tree().quit())
	session_ended.connect(bye)
	join_failed.connect(bye)
	return true

## Server: the table view (past the door with the token) comes in, with no character.
@rpc("any_peer", "reliable")
func _rpc_watch(version := "") -> void:
	if not is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if version != VERSION or not _watch_ok.has(peer) or players.has(peer):
		_refuse(peer, "The table view couldn't join this game.")
		return
	players[peer] = {"name": WATCH_NAME, "cids": [], "watch": true}
	_rpc_players.rpc(players)
	players_changed.emit()
	_rpc_welcome.rpc_id(peer)
	_push_handouts("", peer)
	status.emit("📺 The table view is open. Drag its window onto the TV.")

## The DM's Kick (and Kick and bar) on the Party tab. A barred player can't come back, under that name or with
## that character, until the game closes.
func _kick(pid: int, bar: bool) -> bool:
	if pid == 1 or not players.has(pid):
		return false
	var nm := str(players[pid].name)
	if bar:
		barred.names[nm.to_lower()] = nm
		for cid in players[pid].cids:
			var id := str(engine.C(str(cid)).get("char_id", ""))
			if id != "":
				barred.ids[id] = nm
	engine.log_line("[color=#ff9c8f]The DM removed %s from the game%s.[/color]" % [nm, " and barred them until it closes" if bar else ""])
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer and pid in multiplayer.get_peers():
		_rpc_kicked.rpc_id(pid, "The DM removed you from the game%s." % (" and barred you until it closes" if bar else ""))
		_disconnect_later(pid)
	return true

## Let a barred player back in (by the name they were barred under).
func _unbar(nm: String) -> bool:
	var key := nm.to_lower()
	if not barred.names.has(key):
		return false
	var shown := str(barred.names[key])
	barred.names.erase(key)
	for id in barred.ids.keys():
		if str(barred.ids[id]) == shown:
			barred.ids.erase(id)
	status.emit("%s may join again." % shown)
	return true

## Run `f` (something that changes the game) and put everything back as it was if it hits a script error, so
## a bad sheet or request can't leave the table half changed. Returns false if it had to.
func _guarded(f: Callable) -> bool:
	var snap := {"state": state.duplicate(true), "sheets": sheets.duplicate(true), "roster": roster.duplicate(true), "players": players.duplicate(true)}
	_errors.begin()
	f.call()
	if _errors.end() == 0:
		return true
	_restore(snap.state)
	sheets = snap.sheets
	roster = snap.roster
	players = snap.players
	return false

## Refill `state` from a copy (the engine keeps a reference to this very dictionary).
func _restore(snap: Dictionary) -> void:
	state.clear()
	for k in snap:
		state[k] = snap[k]
	engine.events = []

func _join_character(ch: Dictionary, peer: int, player_name: String) -> String:
	# Going back to before someone joined would take their character away again: start the undo list afresh.
	_undo_clear()
	var incoming := Progression.strip_history(ch)
	PortraitTemplates.apply_default(incoming)
	# Reconnecting after a dropped connection: take the old token back instead of adding a twin.
	var c := _orphan_for(ch)
	var how := "rejoined and takes back"
	if c.is_empty() and _roster_on():
		# In a saved game a player's character the DM is holding (brought in from the away list, or taken over
		# with the owner picker) goes back to whoever joins with that very character.
		var held := _pc_on_map(str(incoming.get("id", "")))
		if not held.is_empty() and int(held.owner) == 1 and str(held.get("player", "")) != "":
			c = held
	if c.is_empty():
		var e := _roster_match(incoming, player_name)
		if not e.is_empty():
			incoming.id = str(e.id)
			e.player = player_name
			c = engine.C(_roster_enter(e, peer))
			how = "is back as"
	if c.is_empty():
		var cid := add_character(ch, peer)
		engine.C(cid).player = player_name
		engine.log_line("[color=#8fd0ff]%s joined as %s.[/color]" % [player_name, ch.get("name", "?")])
		_deliver_sheet(peer, cid, incoming)
		return cid
	c.owner = peer
	c.player = player_name
	c.erase("orphan")
	# Its familiar, steed or other summons were handed to the DM with it.
	for o in engine.all_combatants():
		if o.get("orphan", false) and int(o.owner) == 1 and str(o.get("summoner", "")) == str(c.id):
			o.owner = peer
			o.erase("orphan")
	engine.log_line("[color=#8fd0ff]%s %s %s.[/color]" % [player_name, how, c.name])
	_merge_build(c, incoming)
	_deliver_sheet(peer, str(c.id), incoming)
	return str(c.id)

## The sheet the game holds goes back to the player who just joined with it, so XP, loot and levels awarded
## while they were away (or disconnected) reach the copy on their own machine.
func _deliver_sheet(peer: int, cid: String, incoming: Dictionary) -> void:
	if peer == 1 or not multiplayer.multiplayer_peer is ENetMultiplayerPeer or not sheets.has(cid):
		return
	if _roster_on():
		_rpc_campaign_sheet.rpc_id(peer, sheets[cid])
	elif sheets[cid] != incoming:
		_rpc_store_sheet.rpc_id(peer, sheets[cid], "", {})

## A character left behind by a player whose connection dropped, matching the one now joining. Matched by
## character id only (premades carry the id their player's machine always gives them: see premade_id), so
## nobody can take over someone else's character by giving theirs the same name.
func _orphan_for(ch: Dictionary) -> Dictionary:
	var id := str(ch.get("id", ""))
	if id == "":
		return {}
	for c in engine.all_combatants():
		if c.kind != "pc" or not c.get("orphan", false) or int(c.owner) != 1:
			continue
		if str(c.get("char_id", "")) == id:
			c.erase("orphan")
			return c
	return {}

func _disconnect_later(peer: int) -> void:
	await get_tree().create_timer(0.5).timeout
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer and peer in multiplayer.get_peers():
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(peer)

@rpc("authority", "reliable")
func _rpc_kicked(reason: String) -> void:
	_kick_reason = reason
	if joining:
		_fail_join(reason)
		return
	last_end_kind = "kicked"
	session_ended.emit(reason)
	status.emit(reason)
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_reset()

## What the players' machines are sent: the state less any hidden trap or secret door, so nothing in a client's
## memory gives one away (the DM's own screen keeps them). The live state is never changed.
func _player_state() -> Dictionary:
	var objs = state.get("objects", null)
	var secret := func(o): return o is Dictionary and (MapObjects.hidden(o) or Quests.secret_npc(o))
	var hide_objs: bool = objs is Array and objs.any(secret)
	# Quests: the DM's own notes on them stay on the DM's machine.
	var qs = state.get("quests", null)
	var hide_notes: bool = qs is Array and qs.any(func(q): return q is Dictionary and str(q.get("dm_note", "")) != "")
	# The calendar's schedule (when the next raid or boss comes, and what) stays with the host until the warning.
	var cal = state.get("cal", null)
	var hide_cal: bool = cal is Dictionary and not cal.is_empty()
	# Monsters kept off an endless map (MapStream._park) stay with the host.
	var strm = state.get("stream", null)
	# ...and so does the world map's memory (MapStream atlas): players ask for it when they open the map.
	var hide_parked: bool = strm is Dictionary and (strm.has("parked") or strm.has("atlas") or strm.has("realms"))
	# Armory chat 24: the world spec travels once (_share_spec), then only its changed parts; the state just points at it.
	var hide_spec: bool = strm is Dictionary and strm.get("spec", null) is Dictionary
	if not hide_objs and not hide_notes and not hide_cal and not hide_parked and not hide_spec:
		return state
	var st := state.duplicate(false)
	if hide_parked or hide_spec:
		st.stream = strm.duplicate(false)
		st.stream.erase("parked")
		st.stream.erase("atlas")
		st.stream.erase("realms")   # the other realms' records (Realms.swap) stay with the host too
		if hide_spec:
			st.stream.erase("spec")
			st.stream.spec_ref = true
	if hide_cal:
		st.cal = GameCalendar.for_players(cal)
	if hide_objs:
		st.objects = objs.filter(func(o): return not secret.call(o))
	if hide_notes:
		st.quests = Quests.for_players(qs)
	return st

@rpc("authority", "reliable")
func _rpc_state(st: Dictionary, events: Array) -> void:
	_restore_spec(st)
	_set_state(st)
	state_changed.emit(events)

# ---- the world spec on the wire (armory chat 24, WorldShare)

var _spec_have := {}      # host: peer -> the parts (WorldShare.keys) of the spec that peer holds
var _wspec := {}          # player: the spec the host has sent, built up from its deltas

## Host: make sure every player (or just `only`) holds the world's current spec before the next state reaches them. The
## spec leaves the host once; after that only the parts that changed go (a land stroke, a dial), never the DM's squares.
func _share_spec(only := 0) -> void:
	if not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	var strm = state.get("stream", null)
	var sp = strm.get("spec", null) if strm is Dictionary else null
	if not sp is Dictionary:
		_spec_have.clear()
		return
	var pub := WorldShare.for_players(sp)
	var now := WorldShare.keys(pub)
	for id in ([only] if only != 0 else multiplayer.get_peers()):
		var have: Dictionary = _spec_have.get(id, {})
		if have == now:
			continue
		_rpc_world_spec.rpc_id(id, WorldShare.delta(pub, have))
		_spec_have[id] = now

@rpc("authority", "reliable")
func _rpc_world_spec(d: Dictionary) -> void:
	_wspec = WorldShare.merge(_wspec, d)

## Player: put the world's spec back in a state the host sent (it holds a pointer, not the spec).
func _restore_spec(st: Dictionary) -> void:
	var strm = st.get("stream", null)
	if strm is Dictionary and strm.get("spec_ref", false):
		strm.erase("spec_ref")
		strm.spec = _wspec

## Whether `peer` may use the World Painter on the running world: the host always, a player when the host shares it.
func can_paint(peer: int) -> bool:
	var strm = state.get("stream", null)
	if not (strm is Dictionary and bool(strm.get("adv", false)) and strm.get("spec", null) is Dictionary):
		return false
	return peer == 1 or bool(state.get("paint_share", false))

## A live edit of the world's painted ground from the painter (host, or a player the host shares it with). Only ground
## the party has not made yet changes: what is on the map stays as it is. The world's shape and start are kept.
func _world_edit(peer: int, req: Dictionary) -> void:
	if not can_paint(peer):
		_tell(peer, "The World Painter is the host's to share." if peer != 1 else "This world has no painter spec: start a new adventure in a painted or paintable world.")
		return
	if not req.get("spec", null) is Dictionary:
		return
	var strm: Dictionary = state.stream
	var merged := WorldShare.live_merge(strm.spec, req.spec, peer == 1 and bool(req.get("detail", false)))
	if merged.is_empty():
		_tell(peer, "That world could not be read.")
		return
	strm.spec = merged
	strm.spec_stamp = WorldSpec.stamp_of(merged, int(strm.set.get("seed", 0)))
	WorldSpec.touch(strm)
	engine.log_line("[color=#a59cb5]%s repainted the land ahead: ground the party has not reached yet.[/color]" % (str(players.get(peer, {}).get("name", "A player")) if peer != 1 else "The DM"))

@rpc("authority", "reliable")
func _rpc_sheets(s: Dictionary) -> void:
	sheets = s
	sheets_changed.emit()

## The server tells a character's owner to save a changed sheet (level-up, restore, XP) on their disk.
@rpc("authority", "reliable")
func _rpc_store_sheet(sheet: Dictionary, label: String, old_sheet: Dictionary) -> void:
	store_local(sheet, label, old_sheet)

## The server hands a player the campaign's copy of the character they joined with. It is saved even if the
## character was never saved on this machine (a premade), so it can come back to the same game next time.
@rpc("authority", "reliable")
func _rpc_campaign_sheet(sheet: Dictionary) -> void:
	store_local(sheet, "", {}, true)

@rpc("authority", "reliable")
func _rpc_status(text: String) -> void:
	status.emit(text)

@rpc("authority", "reliable")
func _rpc_players(p: Dictionary) -> void:
	players = p
	players_changed.emit()

@rpc("authority", "reliable")
func _rpc_portrait(key: String, bytes: PackedByteArray) -> void:
	CharacterStore.register_portrait(key, bytes)
	portrait_arrived.emit(key)

## Change a PC's portrait (and token colour) mid-game. The image is already saved on this machine under
## `key`; its bytes travel with the request so the DM can share it with everyone.
func set_portrait(cid: String, key: String, template := "", color := "") -> void:
	var bytes := CharacterStore.get_portrait_bytes(key)
	if is_server():
		_apply_portrait(1, cid, key, bytes, template, color)
	else:
		_rpc_set_portrait.rpc_id(1, cid, key, bytes, template, color)

const PORTRAIT_MAX_BYTES := 2 * 1024 * 1024

@rpc("any_peer", "reliable")
func _rpc_set_portrait(cid: String, key: String, bytes: PackedByteArray, template: String, color: String) -> void:
	if is_server():
		_apply_portrait(multiplayer.get_remote_sender_id(), cid, key, bytes, template, color)

func _apply_portrait(peer: int, cid: String, key: String, bytes: PackedByteArray, template: String, color: String) -> void:
	var c = engine.C(cid)
	if c.is_empty() or c.kind != "pc" or not can_control(peer, c):
		return
	if not CharacterStore.valid_portrait_key(key) or bytes.is_empty() or bytes.size() > PORTRAIT_MAX_BYTES \
			or Image.new().load_png_from_buffer(bytes) != OK:
		_tell(peer, "That portrait couldn't be used (it must be a PNG under 2 MB).")
		return
	CharacterStore.register_portrait(key, bytes)
	portrait_arrived.emit(key)
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_portrait.rpc(key, bytes)
	c.portrait = key
	if Color.html_is_valid(color):
		c.color = "#" + Color(color).to_html(false)
	if sheets.has(cid):
		var sheet: Dictionary = sheets[cid]
		sheet.portrait = key
		sheet.portrait_template = template if PortraitTemplates.has(template) else ""
		sheet.erase("portrait_auto")  # chosen by the player now
		sheet.color = c.color
		_store_for_owner(c, sheet, "", {})
	engine.log_line("%s has a new portrait." % c.name)
	_broadcast([])
	_broadcast_sheets()

# ---------------------------------------------------------------- background pictures over the network
# The host offers the map's picture by key (a hash of its bytes); a player who has it already (from earlier,
# kept on disk) says nothing, one who hasn't asks for it and gets it in BG_CHUNK pieces on a channel of its
# own, so the game's state isn't held up behind it. bg_progress tells the screen how far along it is.

const BG_CHUNK := 64 * 1024
const BG_CHUNKS_PER_FRAME := 4
const BG_CHANNEL := 2
## Server: pictures being sent, [{peer, key, bytes, next}].
var _bg_out: Array = []
## Player: pictures arriving, key -> {total, parts: Array, got}.
var _bg_in := {}
## Player: pictures downloaded and offers answered from what was already here (for tests and the status line).
var bg_downloads := 0
var bg_cached_hits := 0
## Host: pictures sent to players (each a whole download).
var bg_sends := 0

func _offer_bg(key: String, peer := 0) -> void:
	if key == "" or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	var n := CharacterStore.get_bg_bytes(key).size()
	if n == 0:
		return
	if peer == 0:
		_rpc_bg_offer.rpc(key, n)
	else:
		_rpc_bg_offer.rpc_id(peer, key, n)

@rpc("authority", "reliable")
func _rpc_bg_offer(key: String, size: int) -> void:
	if CharacterStore.has_bg(key):
		bg_cached_hits += 1
		bg_arrived.emit(key)
		return
	if _bg_in.has(key) or size <= 0 or size > 64 * 1024 * 1024:
		return
	var total := ceili(float(size) / BG_CHUNK)
	var parts: Array = []
	parts.resize(total)
	_bg_in[key] = {"total": total, "parts": parts, "got": 0}
	bg_progress.emit(key, 0.0)
	_rpc_bg_want.rpc_id(1, key)

@rpc("any_peer", "reliable")
func _rpc_bg_want(key: String) -> void:
	if not is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	var bytes := CharacterStore.get_bg_bytes(key)
	if bytes.is_empty() or _bg_out.any(func(o): return o.peer == peer and o.key == key):
		return
	bg_sends += 1
	_bg_out.append({"peer": peer, "key": key, "bytes": bytes, "next": 0})

@rpc("authority", "reliable", "call_remote", BG_CHANNEL)
func _rpc_bg_chunk(key: String, idx: int, total: int, data: PackedByteArray) -> void:
	var inc: Dictionary = _bg_in.get(key, {})
	if inc.is_empty() or int(inc.total) != total or idx < 0 or idx >= total or inc.parts[idx] != null:
		return
	inc.parts[idx] = data
	inc.got = int(inc.got) + 1
	bg_progress.emit(key, float(inc.got) / total)
	if int(inc.got) < total:
		return
	_bg_in.erase(key)
	var all := PackedByteArray()
	for p in inc.parts:
		all.append_array(p)
	if CharacterStore.register_bg(key, all):
		bg_downloads += 1
		bg_arrived.emit(key)
	else:
		status.emit("The map picture arrived damaged; it will be sent again when the map changes.")

func _process(_delta: float) -> void:
	if _bg_out.is_empty() or not is_server():
		return
	var peers := multiplayer.get_peers()
	var o: Dictionary = _bg_out[0]
	if not int(o.peer) in peers:
		_bg_out.pop_front()
		return
	var bytes: PackedByteArray = o.bytes
	var total := ceili(float(bytes.size()) / BG_CHUNK)
	for i in BG_CHUNKS_PER_FRAME:
		var at: int = o.next
		if at >= total:
			break
		_rpc_bg_chunk.rpc_id(int(o.peer), str(o.key), at, total, bytes.slice(at * BG_CHUNK, mini(bytes.size(), (at + 1) * BG_CHUNK)))
		o.next = at + 1
	if int(o.next) >= total:
		_bg_out.pop_front()

@rpc("any_peer", "reliable")
func _rpc_request(req: Dictionary) -> void:
	if not is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not players.has(peer):
		return   # only players who have brought a character in may ask for anything
	var why := request_problem(req, peer)
	if why != "":
		status.emit("Ignored a broken request from %s (%s)." % [str(players[peer].name), why])
		_tell(peer, "The DM's game couldn't use that (%s). If it keeps happening, check you both run the same release." % why)
		return
	_handle(peer, req)

# ---------------------------------------------------------------- checking requests
# Every request from a player's machine is looked over before the game acts on it: a known shape for the
# fields most requests carry, nothing the DM alone may ask for, and a sane size. What gets past and still
# breaks a script halfway is rolled back in _handle (see ErrorWatch), so the table is never left half changed.

const REQ_MAX_BYTES := 1024 * 1024
const REQ_STRINGS := ["type", "cid", "aid", "uid", "op", "mode", "kind", "skill", "ability", "tool", "spell", "item",
	"what", "label", "key", "text", "name", "base", "dtype", "infusion", "window", "pick", "a_pick", "b_pick", "theme", "npc", "qid", "obj", "status", "code"]
const REQ_NUMBERS := ["qty", "minutes", "seconds", "amount", "days", "value", "delta", "feet", "rounds", "dc", "mod", "adv",
	"adv_a", "adv_b", "i", "hp", "temp_hp", "max_hp"]
const REQ_ARRAYS := ["cids", "targets", "away", "cells", "pts", "ids"]
const REQ_DICTS := ["params", "sheet", "coins", "spells", "slots", "res"]
const REQ_BOOLS := ["on", "use", "never", "always", "free", "hidden", "group", "final", "resources", "move", "bar", "reveal", "half", "long"]
## Requests the DM's own screen sends; players never may (the DM is the host, so these never arrive by network).
const DM_ONLY_UNPREFIXED := ["undo", "undo_answer"]

## What is wrong with a request from a player's machine ("" = nothing).
static func request_problem(req: Dictionary, peer: int) -> String:
	var typ = req.get("type", null)
	if not typ is String or typ == "" or typ.length() > 40:
		return "no request type"
	if peer != 1 and (typ.begins_with("dm_") or typ in DM_ONLY_UNPREFIXED):
		return "only the DM can do that"
	if var_to_bytes(req).size() > REQ_MAX_BYTES:
		return "too big"
	for k in req:
		if not k is String:
			return "a field without a name"
		var v = req[k]
		if k in REQ_STRINGS and not (v is String or v is StringName):
			return "%s should be text" % k
		if k in REQ_NUMBERS and not (v is int or v is float or v is bool):
			return "%s should be a number" % k
		if k in REQ_ARRAYS and not v is Array:
			return "%s should be a list" % k
		if k in REQ_DICTS and not v is Dictionary:
			return "%s should be a record" % k
		if k in REQ_BOOLS and not (v is bool or v is int):
			return "%s should be yes or no" % k
	# "pid": a player's peer number (dm_kick) or a crafting project's id ("cr3").
	if req.has("pid") and not (req.pid is String or req.pid is int):
		return "pid should be a name or number"
	for k in ["cids", "targets", "away", "ids"]:
		if req.get(k, []) is Array and (req.get(k, []) as Array).any(func(x): return not (x is String or x is StringName)):
			return "%s should list names" % k
	if req.get("cells", []) is Array and (req.get("cells", []) as Array).any(func(x): return not x is Vector2i):
		return "cells should list squares"
	if req.has("at") and not (req.at == null or req.at is Vector2i):
		return "at should be a square"
	if req.has("to") and not (req.to == null or req.to is Vector2i or req.to is String):
		return "to should be a square or a creature"
	if req.has("id") and not (req.id is String or req.id is int):
		return "id should be a name or number"
	if typ == "move" and not req.get("to", null) is Vector2i:
		return "a move needs a square"
	if typ == "action" and not req.get("aid", null) is String:
		return "an action needs its name"
	return ""

# ---------------------------------------------------------------- chat
# Every line goes through the DM's game: players send what they typed to the host, which checks it, rolls any
# dice there (so nobody can fake a roll), and sends it on. Lines for everyone go into the log (state.log), so a
# player who joins late reads them and they are saved with the game. Whispers go to the people named and to
# the DM, who sees every whisper (the DM's choice, 2026-11, plan chat 9); a player who rejoins gets the
# whispers they were part of again.

const CHAT_MAX := 500
const WHISPER_KEEP := 200
var _whispers: Array = []   # server: [{"line", "names": [player names who may read it]}], oldest first

## Host only sends lines out: a player can't put words in someone else's mouth.
@rpc("authority", "call_local", "reliable")
func _rpc_chat(text: String) -> void:
	chat_received.emit(text)

## Say something. `to`: the peers to whisper to (empty: everyone). "/w Name text" whispers too; "/roll 2d6+3",
## "/r", and "/hroll" (to the DM only) roll dice on the host.
func send_chat(text: String, to: Array = []) -> void:
	text = text.strip_edges()
	if text == "":
		return
	if is_server():
		_chat_in(1, text, to)
	elif multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_chat_in.rpc_id(1, text, to)

@rpc("any_peer", "reliable")
func _rpc_chat_in(text, to) -> void:
	if not is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not players.has(peer) or not text is String or not to is Array or to.size() > MAX_PLAYERS or to.any(func(p): return not p is int):
		return
	_chat_in(peer, text, to)

## Server: a line from `peer`, checked and sent where it goes.
func _chat_in(peer: int, text: String, to: Array) -> void:
	text = text.strip_edges().left(CHAT_MAX)
	if text == "":
		return
	var who := str(players.get(peer, {}).get("name", my_name)).replace("[", "(")
	var words: PackedStringArray = text.split(" ", false)
	var cmd: String = words[0].to_lower()
	if cmd in ["/w", "/whisper", "/msg"]:
		if words.size() < 3:
			_chat_to(peer, "[color=#ff9c8f]Whisper with /w Name message.[/color]")
			return
		var target := _peer_named(words[1])
		if target == 0:
			_chat_to(peer, "[color=#ff9c8f]Nobody called \"%s\" is here.[/color]" % words[1].replace("[", "("))
			return
		to = [target]
		text = " ".join(words.slice(2))
	var line := "[b]%s:[/b] %s" % [who, text.replace("[", "(")]
	if cmd in ["/roll", "/r", "/hroll", "/gmroll", "/dmroll"]:
		var private: bool = cmd != "/roll" and cmd != "/r"
		var rolled := _chat_roll(who, Array(words.slice(1)), private)
		if rolled == "":
			_chat_to(peer, "[color=#ff9c8f]Can't roll \"%s\". Try /roll 1d20+5, /roll 2d6+3, or /roll 1d20+4 adv.[/color]" % " ".join(words.slice(1)).replace("[", "("))
			return
		if private:
			# Only the roller and the DM see it.
			_whisper(peer, [1], "[color=#a59cb5][i](private)[/i][/color] " + rolled)
			return
		line = rolled
	var picked: Array = to.filter(func(p): return players.has(int(p)) and int(p) != peer)
	if not to.is_empty():
		if picked.is_empty():
			_chat_to(peer, "[color=#ff9c8f]They have left the game.[/color]")
			return
		var names: Array = picked.map(func(p): return str(players[int(p)].name).replace("[", "("))
		_whisper(peer, picked, "[color=#c8a0ff][i](whisper to %s)[/i][/color] %s" % [", ".join(names), line])
		return
	# For everyone: into the log (saved with the game, read by late joiners) and out to every screen.
	var lines: Array = state.get("log", [])
	lines.append("[color=#9fe6ff]%s[/color]" % line)
	if lines.size() > 300:
		lines = lines.slice(lines.size() - 300)
	state.log = lines
	_rpc_chat.rpc(line)

## The roll a chat command asks for, as a line ("" when the dice can't be read).
func _chat_roll(who: String, parts: Array, private: bool) -> String:
	var expr := "1d20"
	var adv := 0
	if not parts.is_empty() and str(parts[-1]).to_lower() in ["adv", "advantage", "dis", "disadvantage"]:
		adv = 1 if str(parts[-1]).to_lower().begins_with("adv") else -1
		parts.pop_back()
	if not parts.is_empty():
		expr = "".join(parts).to_lower()
	if not _valid_dice(expr):
		return ""
	var r = Dice.roll(expr)
	var shown: String = str(r.rolls)
	if adv != 0 and expr.begins_with("1d20"):
		# Advantage / disadvantage: roll the d20 twice and keep the higher / lower.
		var r2 = Dice.roll(expr)
		var keep = r if (r.total >= r2.total) == (adv > 0) else r2
		shown = "%s / %s (%s)" % [str(r.rolls), str(r2.rolls), "adv" if adv > 0 else "dis"]
		r = keep
	return "[b]%s[/b] rolls %s%s: %s = [b][color=#ffd166]%d[/color][/b]" % [who, expr, " (to the DM)" if private else "", shown, r.total]

## Send a whisper line to its sender, the people it is for and the DM, and keep it for when they rejoin.
func _whisper(from: int, to: Array, line: String) -> void:
	var peers := {from: true, 1: true}
	for p in to:
		peers[int(p)] = true
	var names: Array = []
	for p in peers:
		if players.has(p):
			names.append(str(players[p].name))
		_chat_to(p, line)
	_whispers.append({"line": line, "names": names})
	if _whispers.size() > WHISPER_KEEP:
		_whispers = _whispers.slice(_whispers.size() - WHISPER_KEEP)

## One line to one screen.
func _chat_to(peer: int, line: String) -> void:
	if peer == 1 or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		if peer == 1 or peer == my_peer():
			chat_received.emit(line)
	elif peer in multiplayer.get_peers():
		_rpc_chat.rpc_id(peer, line)

## The peer whose player name starts with `nm` (case doesn't matter; an exact name wins), 0 if none or several.
func _peer_named(nm: String) -> int:
	var key := nm.to_lower()
	var hits: Array = []
	for p in players:
		var pn := str(players[p].name).to_lower()
		if pn == key or pn.trim_suffix(" (dm)") == key:
			return int(p)
		if pn.begins_with(key):
			hits.append(int(p))
	return hits[0] if hits.size() == 1 else 0

## A player who has just (re)joined gets the whispers they were part of.
func _send_whispers(peer: int) -> void:
	var nm := str(players.get(peer, {}).get("name", ""))
	for w in _whispers:
		if nm in w.names:
			_chat_to(peer, w.line)

## A dice expression we're willing to roll: terms like 2d6, d20, +3, at most 100 dice of up to d1000.
func _valid_dice(expr: String) -> bool:
	var re := RegEx.create_from_string("^([+-]?(\\d*d\\d+|\\d+))+$")
	if re.search(expr) == null:
		return false
	var dice := 0
	for t in Dice.parse(expr):
		if t.has("n"):
			dice += absi(int(t.n))
			if int(t.s) < 1 or int(t.s) > 1000:
				return false
	return dice <= 100

func _broadcast(events: Array) -> void:
	if not is_server():
		return
	if _backstage:
		# A backstage edit: saved straight into the scene book and shown to the DM only (see _handle_backstage).
		_commit_backstage()
		_edit_events = events.duplicate()
		_save_dirty = true
		return
	# Lines only the DM sees (secret rolls, hidden DCs): shown once the request is really through.
	var notes: Array = _dm_notes
	_dm_notes = []
	if not engine.fix_wait.is_empty():
		_fix_ask_player()
		events = []
		notes = []
	elif not _fix_mutes.is_empty():
		_fix_keep_mutes()
	for n in notes:
		chat_received.emit("[color=#a59cb5][i](only you see this)[/i][/color] " + str(n))
	# The request is through: the state it started from is now an undo step (see "undo").
	_undo_push()
	_undo_publish()
	# Movement left is derived from speed; refresh the cached number before clients see it
	# (a DM-applied condition or a reaction may have changed the mover's speed).
	# Riders stay on their mounts, and summons that have vanished or run out leave the map.
	engine.settle_mounts()
	# Fliers knocked prone, stopped or out of flight in mid-air fall (PHB p.191).
	var before_fall: int = engine.events.size()
	engine.settle_fliers()
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_fall))
	if state.in_combat:
		engine.sync_move(engine.current())
	# Armory chat 13: a plane shift (Cubic Gate, Amulet of the Planes) takes the whole party to another realm.
	if state.get("plane_trip", null) is Dictionary:
		var trip: Dictionary = state.plane_trip
		state.erase("plane_trip")
		var tripper: Dictionary = engine.C(str(trip.get("by", "")))
		if not tripper.is_empty():
			var before_trip: int = engine.events.size()
			_plane_go(tripper, str(trip.get("to", "")), str(trip.get("how", "magic")), bool(trip.get("random", false)))
			if not is_same(events, engine.events):
				events.append_array(engine.events.slice(before_trip))
	# Combat test chat 13: Teleport to a town the party has been to takes the whole party there.
	if state.get("teleport_trip", null) is Dictionary:
		var ttrip: Dictionary = state.teleport_trip
		state.erase("teleport_trip")
		if Adventure.on(state) and not state.in_combat and ttrip.get("to", null) is Vector2i:
			var before_tp: int = engine.events.size()
			var res_tp: Dictionary = MapStream.relocate(engine, ttrip.to)
			_stream_apply(res_tp, engine.events, true)
			engine.log_line("[color=#c9b8ff][b]✨ The party steps out near %s.[/b][/color]" % str(ttrip.get("town", "the town")))
			_save_dirty = true
			if not is_same(events, engine.events):
				events.append_array(engine.events.slice(before_tp))
	# Creatures that drop let go of what they hold; then, on an endless map, new ground appears where the party
	# can see the edge (which may move everything: the events' cells move with it).
	MapObjects.sweep(engine)
	# Floating disks, Alarm and Tiny Hut wards running out; vehicles left alone and the thieves who find them (Hauling).
	var before_haul: int = engine.events.size()
	Hauling.tick(engine)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_haul))
	# Hidden traps and secret doors that have come into view: the party's passive Perception spots them.
	var before_notice: int = engine.events.size()
	MapObjects.notice(engine)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_notice))
	# An awake Mirror of Life Trapping draws in whoever sees their reflection (armory chat 13).
	var before_mirror: int = engine.events.size()
	Inventory.WM.watch(engine)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_mirror))
	# Armory chat 14: a talisman picked up by the wrong hands burns them; a tower's shade shows itself to great heroes.
	var before_touch: int = engine.events.size()
	Inventory.AF.touch_check(engine)
	Inventory.AF.spawn_shades(engine)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_touch))
	# Loot picked up, potions drunk, scrolls read: save what changed to the characters' sheets.
	_sync_gear()
	_stream_update(events)
	# Adventure mode: fights that start themselves, towns and danger in the log.
	_adventure_tick(events)
	# The calendar: the light of the time of day, raids and the season's boss (see GameCalendar).
	_calendar_tick(events)
	# Quests: goals met or lost, Adventure quest monsters put down (see "NPCs and quests").
	_quest_tick(events)
	# A fight in reach of a town (a raid, an ambush, a town under attack): its watch turns out (Adventure "the town watch").
	_watch_tick(events)
	# Initiative just rolled: a player with Guidance on is asked whether to add it; the first turn waits for that.
	var before_init: int = engine.events.size()
	if _init_offer_next():
		_maybe_run_ai.call_deferred()
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before_init))
	# Fog of war: whatever the party sees now (or saw along the way) is remembered.
	Fog.update_seen(engine, events)
	_publish_scenes()
	# Something happened: the next autosave has work to do. A fight that just ended is saved right away.
	_save_dirty = true
	if _was_fighting and not state.in_combat and _roster_on():
		_autosave.call_deferred(true)
	_was_fighting = state.in_combat
	# The DM working backstage keeps the live game's log, but its moves and effects belong to another map.
	state_changed.emit(events if _edit.is_empty() else events.filter(func(e): return e.get("t", "") == "log"))
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_share_spec()
		_rpc_state.rpc(_player_state(), events)

## Endless maps (MapStream): grow the map toward any edge the party can see, place wandering monsters that
## turned up in the new ground, and tell clients how far everything moved.
## `toward`: cells a party creature is about to walk to (ground near them is made before the walk). Returns
## how far everything moved.
func _stream_update(events: Array, toward: Array = []) -> Vector2i:
	# Wandering groups are built for a party of this size.
	if MapStream.enabled(state):
		state.stream.psize = maxi(1, engine.all_combatants().filter(func(c): return c.kind == "pc" and c.team == "party").size())
		# ...and for the hour: robbers work the roads after dark (Sites).
		state.stream.night = GameCalendar.hour(state) >= 20 or GameCalendar.hour(state) < 5
	# World generation 8: the season shows on the ground; when it turns, the map is repainted.
	_season_check(events)
	var res: Dictionary = MapStream.update(engine, toward)
	if res.is_empty():
		return Vector2i.ZERO
	return _stream_apply(res, events)

## Apply a change of the endless map's ground (MapStream.update or relocate): tell clients how far everything moved,
## take away what left with the old ground, bring back parked monsters and place the wandering ones that turned up.
func _stream_apply(res: Dictionary, events: Array, quiet := false) -> Vector2i:
	var d: Vector2i = res.shift
	if d != Vector2i.ZERO:
		# An earlier map_shift in the same request (ground made before a walk) keeps its own offset.
		for e in events:
			if not (e is Dictionary and e.get("t", "") == "map_shift"):
				MapStream.shift_in_place(e, d)
		events.append({"t": "map_shift", "d": d})
		# Characters away from this map come back to the spot they left, which has moved like everything else.
		for e in roster.values():
			if str(e.get("scene", "")) == active_scene and _pc_on_map(str(e.id)).is_empty():
				MapStream.shift_in_place(e.c, d)
				MapStream.shift_in_place(e.get("companions", []), d)
	for id in res.get("remove", []):
		var t: Dictionary = engine.C(str(id))
		if not t.is_empty():
			Quests.creature_gone(state, t)
			_remove_creature(t)
	# Monsters that left the map with their ground are back where they were.
	for id in res.get("back", []):
		var b: Dictionary = engine.C(str(id))
		if not b.is_empty() and state.in_combat and not state.get("fight_only", false) and engine.alive(b):
			_join_initiative(b)
	var named := {}
	for f in res.get("foes", []):
		var probe := CombatantFactory.from_monster("probe", str(f.mid))
		var at: Vector2i = f.pos
		# (A sea creature only in the water.)
		if not _fits(probe, at, "", true) or not MapStream.medium_ok(engine, probe, at):
			continue
		var cid := add_monster(str(f.mid), at)
		# A wandering group knows its own: when one is seen or attacked, the rest come too (Adventure).
		if str(f.get("group", "")) != "":
			engine.C(cid).group = str(f.group)
		# Armory chat 23: one of the DM's monster groups (DetailPaint: beaten once, gone for good).
		if str(f.get("dgrp", "")) != "":
			engine.C(cid).dgrp = str(f.dgrp)
		# A camp's chief has a name of their own.
		if str(f.get("name", "")) != "":
			engine.C(cid).name = str(f.name)
		# A lair's boss (its fall clears the lair), and fortress bowmen who duck behind the wall after shooting.
		if str(f.get("lair", "")) != "" and f.get("boss", false):
			engine.C(cid).lair_boss = str(f.lair)
			# At home in its lair: a boss with lair actions (an adult dragon) takes them (CombatEngine "lair actions").
			engine.C(cid).in_lair = true
		if f.get("ducks", false):
			engine.C(cid).ducks = true
		# A minor site's keepers (Sites); the bandits of a toll wait to be paid before they fight (parley).
		if str(f.get("site", "")) != "":
			engine.C(cid).site = str(f.site)
		# The attackers of a town under attack (Adventure "towns under attack").
		if str(f.get("assault", "")) != "":
			engine.C(cid).assault = str(f.assault)
		# World generation 10: a unicorn fighting beside the party against its attackers (Feywild).
		if f.get("ally", false):
			engine.C(cid).team = "party"
			engine.C(cid).ai = true
			engine.C(cid).unicorn = str(f.get("unicorn", ""))
			if not engine.C(cid).get("tags", null) is Dictionary:
				engine.C(cid).tags = {}
			engine.C(cid).tags.stealth_adv = true
			engine.C(cid).erase("site")
		if str(f.get("toll", "")) != "":
			engine.C(cid).toll = str(f.toll)
			engine.C(cid).parley = true
			if f.get("toll_boss", false):
				engine.C(cid).toll_boss = true
		named[str(engine.C(cid).name)] = true
	var lines: Array = [] if quiet else ["[color=#a59cb5]New ground comes into view. The map is now %d × %d squares.[/color]" % [state.w, state.h]]
	if not named.is_empty():
		lines.append("[color=#ff9c8f]Something stirs in the newly seen ground: %s.[/color]" % ", ".join(named.keys()))
	for line in lines:
		var before: int = engine.events.size()
		engine.log_line(line)
		# log_line queues the event on engine.events; make sure it reaches this broadcast either way.
		if not is_same(events, engine.events):
			events.append(engine.events[before])
	return d

# ================================================================ Adventure mode (see Adventure)

## An Adventure map has just been loaded: it levels by XP and its monsters play themselves.
func _adventure_begin(fresh: bool) -> void:
	state.erase("adv_over")
	auto_monsters = true
	if advancement() != "xp":
		state.advancement = "xp"
		engine.log_line("[color=#ffd166]Adventure mode levels by XP: every enemy defeated is worth experience, shared by the party.[/color]")
	if not fresh:
		# An adventure saved before the calendar existed starts its days now.
		GameCalendar.ensure(state)
		return
	# A new world: the work its towns gave out belongs to the old one (the DM's own quests stay).
	state.quests = Quests.list(state).filter(func(q): return not q.get("auto", false))
	state.erase("quest_npc")
	# ...and a new run: day 1, 08:00, raids and season bosses on, the light following the sun.
	state.cal = GameCalendar.fresh(state, true)
	var st: Dictionary = state.stream
	engine.log_line("[color=#ffd166][b]🗺 Adventure mode.[/b] The land goes on in every direction and grows more dangerous the farther you go from here. Monsters notice you when you come within sight: hide, or keep to the dark, to slip past.%s[/color]" % (
		(" A town, %s, lies to the east." % Adventure.town_name(st, Adventure.first_town(st))) if Adventure.start_kind(st) == "classic" else ""))
	var goal := _adventure_goal(st)
	if goal != "":
		engine.log_line(goal)
	if Opening.on(st):
		return   # the opening teaches the rest a step at a time, and hints take over after it
	engine.log_line("[color=#a59cb5]Rest %s (🏕 Rest under your portrait). If the whole party falls, the game is over%s.[/color]" % [
		"anywhere no enemy is near" if str(st.get("rest", "safe")) == "safe" else "briefly anywhere safe, and take long rests at an inn",
		": load the last save to try again" if campaign_name != "" else " (host the game under a name to have it saved)"])
	engine.log_line("[color=#a59cb5]Towns have people to talk to: the bounty board and its townsfolk have work for adventurers (a [color=#ffd166]![/color] over someone's head). Walk up and press 💬 Talk; 🧭 Quests keeps track.[/color]")
	engine.log_line("[color=#a59cb5]📅 The days go by (the clock at the top: click it for the calendar). Every few days something comes hunting you, and at the end of each %d-day season something far worse: listen for the warnings.[/color]" % GameCalendar.SEASON_DAYS)

## The first goal of an adventure that sets out from a set piece (Adventure.STARTS), for the log ("" classic).
func _adventure_goal(st: Dictionary) -> String:
	var kind := Adventure.start_kind(st)
	var home := Vector2(Adventure._home(st))
	var town := Adventure.first_town(st)
	var tname := Adventure.town_name(st, town)
	var tc := Vector2(town * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK)
	var far := func(to: Vector2) -> String:
		return "about %d ft %s" % [maxi(50, int(round((to - home).length() * 5.0 / 50.0)) * 50), Quests.compass(to - home)]
	var boss := str(st.start.get("boss", "")) if st.get("start", null) is Dictionary else ""
	match kind:
		Opening.KIND:
			return "[color=#ffd166][b]🛤 The road to %s.[/b] The town is just ahead, to the east. But first, someone by the road needs help.[/color]" % tname
		"town":
			return "[color=#ffd166][b]🏘 You set out from %s.[/b] Work first: read the bounty board in the square, and talk to the townsfolk with a [color=#ffd166]![/color] over their heads. Walk inside a shop to trade; rest at the inn. Then out into the wilds.[/color]" % tname
		"ambush":
			return "[color=#ff9c8f][b]⚔ Ambush![/b] Your cart lies wrecked across the road, and %s and the band close in from the trees. Fight them off: robbers like these keep their takings close, and a strongbox is hidden somewhere nearby.[/color]\n[color=#ffd166]Then follow the road east to %s, %s.[/color]" % [
				boss if boss != "" else "robbers", tname, far.call(tc)]
		"wild":
			var gnome := Quests.start_npc(st, "gnome")
			var mouth := Vector2(Adventure.underdark_rect(st).position) + Vector2(0, 10)
			return "[color=#ffd166][b]🕳 The wilds.[/b] A cave mouth gapes in the rock %s: the %s Mines, dug down toward the Underdark. %s, a gnome, waits beside it, wringing their hands: walk up and press 💬 Talk.[/color]\n[color=#a59cb5]The nearest town, %s, lies %s.[/color]" % [
				far.call(mouth), str(gnome.clan), Quests.npc_name(gnome), tname, far.call(tc)]
		"camp":
			return "[color=#ff9c8f][b]🔥 Smoke on the wind.[/b] A goblin camp stands %s: %s's war band. High risk, high reward: the chief sits on a chest of plunder. Scout it, pick your moment, and don't go in all at once.[/color]\n[color=#a59cb5]If you'd rather start safe, %s lies %s.[/color]" % [
				far.call(Vector2(Adventure.site_center(st))), boss if boss != "" else Adventure.camp_chief(st), tname, far.call(tc)]
	return ""

## After each request: start the fight an enemy group has noticed, bring in whoever has come into sight of the
## one under way, make the stock of any shop a character has walked into, and note towns and danger levels.
func _adventure_tick(events: Array) -> void:
	if _backstage or not is_server() or not Adventure.on(state) or state.get("adv_over", false):
		return
	var before: int = engine.events.size()
	# The watch goes back to its posts after a fight (first, so its guards never start another one).
	for line in Adventure.watch_after_fight(engine):
		engine.log_line(line)
	# Minor sites come upon, and a toll's bandits (see Sites): before the look for fights, so bandits who have
	# stopped talking start one now.
	for line in Sites.tick(engine):
		engine.log_line(line)
	# Polish chat 4: a first adventure's opening moves on a step when the last one is done.
	for line in Opening.tick(engine):
		engine.log_line(line)
	var r: Dictionary = Adventure.tick(engine)
	if r.has("start") and not state.in_combat:
		for sp in r.get("spot", []).slice(0, 3):
			engine.log_line("[color=#ff9c8f]👁 %s spots %s![/color]" % [str(sp[0]), str(sp[1])])
		if r.get("spot", []).is_empty():
			engine.log_line("[color=#ff9c8f]The attack gives you away![/color]")
		engine.start_combat(r.get("surprised", []), r.start)
		_ai_hold = {}
		_maybe_run_ai.call_deferred()
	for id in r.get("join", []):
		var j: Dictionary = engine.C(str(id))
		if not j.is_empty() and not j.id in state.order and state.in_combat:
			_join_initiative(j)
	for c in engine.all_combatants():
		if c.kind == "pc":
			Adventure.shop_for(state, c, true)
	for line in Adventure.notes(engine):
		engine.log_line(line)
	# Lairs come upon, and lairs cleared (see Lairs).
	for line in Lairs.tick(engine):
		engine.log_line(line)
	# World generation 8: landmarks made out from afar, Underdark pockets come upon.
	for line in Landmarks.tick(engine):
		engine.log_line(line)
	for line in Adventure.pocket_tick(engine):
		engine.log_line(line)
	# World generation 9: stairs between realms come upon.
	for line in Realms.tick(engine):
		engine.log_line(line)
	# World generation 10: the Feywild's unicorn domains (curses held at bay, torches out, a saved unicorn).
	for line in Feywild.tick(engine):
		engine.log_line(line)
	for c2 in engine.all_combatants().filter(func(x): return x.get("unicorn_done", false)):
		_unicorn_calm(c2)
	# Armory chat 28: strongholds rise, pay their upkeep, and their garrison goes back to its posts after a fight.
	for line in MapObjects.HOLD.tick(engine):
		engine.log_line(line)
	# Towns under attack: the captain's call for help, and the town saved.
	for line in Adventure.assault_tick(engine):
		engine.log_line(line)
	# Nobody left standing (a trap, a fall): the adventure ends here too.
	if not state.in_combat and _party_fallen():
		_game_over()
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before))

# ================================================================ seasons on the ground, travelling by road (world generation 8)

const SEASON_GROUND := ["[color=#b8e6a0]🌱 Spring comes: flowers open in the grass, the ground runs wet, and the lakes thaw.[/color]",
	"[color=#ffe08a]☀️ Summer comes: the land lies green under a high sun.[/color]",
	"[color=#e8a860]🍂 Autumn comes: the woods turn red and gold, and leaves drift over the paths.[/color]",
	"[color=#cfe6ff]❄️ Winter comes: snow lies over the land, and the lakes freeze at their edges. Ice is slow going, and some of it is thin: a hard blow breaks it.[/color]"]

## The season on the map's ground follows the calendar (MapStream.reseason when it turns).
func _season_check(events: Array) -> void:
	if not MapStream.enabled(state) or not Adventure.on(state) or not MapStream.season_on(state.stream) or not state.get("cal", null) is Dictionary:
		return
	var sea: int = GameCalendar.season(state)
	if sea == MapStream.season_of(state.stream):
		return
	var before: int = engine.events.size()
	MapStream.reseason(engine, sea)
	engine.log_line(SEASON_GROUND[sea])
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before))

## Why the party can't take the road now ("" when it can), for character c setting off.
## Armory chat 28: the party goes home to stronghold `hid` (from a town, a signpost or another stronghold), overland at
## the road-travel pace; a raid due on the way keeps it put, and trouble on the road may stop it short.
func _hold_travel(peer: int, c: Dictionary, hid: String) -> void:
	var h: Dictionary = MapObjects.HOLD.by_id(state, hid)
	var route: Dictionary = {}
	for r in MapObjects.HOLD.travel_options(engine):
		if str(r.key) == "hold:" + hid:
			route = r
	if h.is_empty() or route.is_empty():
		_tell(peer, "There's no stronghold of yours to travel to by that name.")
		return
	var why := ""
	if state.in_combat:
		why = "Not in the middle of a fight."
	elif not engine.resting().is_empty():
		why = "Finish the rest first (🌙 Restcasting)."
	elif Adventure.travel_origin(state, c).has("why") and MapObjects.HOLD.hold_at(engine, c.get("pos", Vector2i(-1, -1))).is_empty():
		why = "Set off from a town, a signpost or one of your strongholds."
	elif Adventure.rest_problem(engine, false) != "":
		why = Adventure.rest_problem(engine, false).replace("rest", "travel")
	if why != "":
		_tell(peer, why)
		return
	var rounds := int(ceil(float(route.hours) * GameCalendar.HOUR))
	GameCalendar.ensure(state)
	var due: int = GameCalendar.due_within(state, rounds)
	if due >= 0:
		engine.log_line("[color=#ff9c8f]🛣 Not now: a raid or the season's boss will find you within %s, before you'd get to %s.[/color]" % [GameCalendar.span_text(due), str(route.name)])
		return
	var from_t: String = GameCalendar.time_text(state)
	engine.pass_time(rounds)
	var res: Dictionary = MapStream.relocate(engine, MapObjects.HOLD.arrival(h))
	_stream_apply(res, engine.events, true)
	var st: Dictionary = state.stream
	st.seen_region = ""
	st.seen_road = ""
	st.seen_town = ""
	engine.log_line("[color=#d9c08a][b]🏰 %s leads the party home to %s[/b]: %s (%s → %s, day %d).[/color]" % [str(c.get("name", "The party")), str(route.name),
		Adventure.travel_text(route), from_t, GameCalendar.time_text(state), GameCalendar.day(state)])
	_save_dirty = true

func _travel_problem(c: Dictionary) -> String:
	if not Adventure.on(state) or not Adventure.roads_on(state.stream):
		return "Roads only run on Adventure maps."
	if state.in_combat:
		return "Not in the middle of a fight."
	if not engine.resting().is_empty():
		return "Finish the rest first (🌙 Restcasting)."
	if state.get("adv_over", false):
		return "The adventure is over."
	var origin: Dictionary = Adventure.travel_origin(state, c)
	if origin.has("why"):
		return str(origin.why)
	var near: String = Adventure.rest_problem(engine, false)
	if near != "":
		return near.replace("rest", "set off")
	return ""

## Take the road (Adventure.travel_options route): the clock moves on by the walking time, and the party arrives at
## the far town's edge, or (1 in 6 every 4 hours) is stopped on the road by a band that fits the place.
func _road_travel(route: Dictionary, who: String) -> void:
	var st: Dictionary = state.stream
	var hours := float(route.hours)
	var rounds := int(ceil(hours * GameCalendar.HOUR))
	GameCalendar.ensure(state)
	var due: int = GameCalendar.due_within(state, rounds)
	if due >= 0:
		var cal: Dictionary = GameCalendar.cal_of(state)
		var what := "the season's boss" if int(cal.get("next_boss", 1 << 30)) - int(state.get("clock", 0)) <= due + 1 else "a raid"
		engine.log_line("[color=#ff9c8f]🛣 Not now: %s will find you within %s, before you'd get to %s. Deal with it first (or travel a shorter way).[/color]" % [
			what, GameCalendar.span_text(due), str(route.name)])
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var stop := Adventure.travel_trouble(hours, rng)
	var dist := float(route.dist)
	var at := Vector2.ZERO
	if stop >= 0.0:
		dist = float(route.dist) * stop / maxf(0.01, hours)
		rounds = int(ceil(stop * GameCalendar.HOUR))
	var pt: Dictionary = Adventure.travel_point(route, dist)
	if pt.is_empty():
		engine.log_line("[color=#a59cb5]The road can't be followed from here.[/color]")
		return
	at = pt.at
	var from_t: String = GameCalendar.time_text(state)
	engine.pass_time(rounds)
	var res: Dictionary = MapStream.relocate(engine, Vector2i(at.round()))
	_stream_apply(res, engine.events, true)
	# The old ground's notes start afresh at the new place.
	st.seen_region = ""
	st.seen_road = ""
	st.seen_town = ""
	var trip := Adventure.travel_text({"dist": dist, "hours": Adventure.travel_hours(dist)})
	if stop < 0.0:
		engine.log_line("[color=#d9c08a][b]🛣 %s leads the party down the road to %s[/b]: %s (%s → %s, day %d). You arrive at the edge of town.[/color]" % [
			who if who != "" else "The party", str(route.name), trip, from_t, GameCalendar.time_text(state), GameCalendar.day(state)])
	else:
		engine.log_line("[color=#d9c08a]🛣 The party sets off down the road to %s (%s → %s, day %d)...[/color]" % [str(route.name), from_t, GameCalendar.time_text(state), GameCalendar.day(state)])
		_travel_ambush(Vector2i(at.round()) - Vector2i(int(st.ox), int(st.oy)), trip)
	_save_dirty = true

## Take the party across a stair between realms (Realms; world generation 9): the map is made afresh round the
## stair's square in the realm it leads to (the other end of it stands there), 10 minutes pass, and the light is
## the realm's (dark below; the surface's own when back up).
func _realm_cross(c: Dictionary, o: Dictionary) -> void:
	var st: Dictionary = state.stream
	var to := str(o.get("to", ""))
	var key := str(o.get("cross", ""))
	var at: Vector2i = o.pos + Vector2i(int(st.ox), int(st.oy))
	var down := str(o.get("k", "")) == "descent"
	var fey_cross := str(o.get("k", "")) in ["fey_ring", "moon_gate"]
	if fey_cross:
		_fey_cross(c, o)
		return
	if down and not Realms.underground(st):
		st.surface_light = str(state.get("light", "bright"))   # what the light was, for coming back up
	engine.pass_time(Realms.CROSS_ROUNDS)
	var res: Dictionary = MapStream.relocate(engine, at, to)
	_stream_apply(res, engine.events, true)
	st.seen_region = ""
	st.seen_road = ""
	st.seen_town = ""
	Realms.mark_found(st, key)
	_realm_light()
	var who := str(c.get("name", "The party"))
	if down:
		engine.log_line("[color=#c9b8ff][b]🕳 %s leads the party down the long stair into %s.[/b] The daylight is gone: only darkvision, your own lights and whatever glows down here show the way. Danger %d to %d.[/color]" % [
			who, Realms.name_of(to), int(Realms.INFO[to].danger[0]), int(Realms.INFO[to].danger[1])])
	else:
		engine.log_line("[color=#c9b8ff][b]🪜 %s leads the party up the stair to %s.[/b][/color]" % [who, Realms.name_of(to)])
	_save_dirty = true

## Step the party across a fey crossing (Feywild; world generation 10): a fairy ring or moon-gate, into the Feywild
## or back out. The map is made afresh round the same square in the other realm; a minute passes; the light is the
## hour's (dim in a twilight region). Coming back after a day or more there: the DMG time warp (Feywild.warp).
func _fey_cross(c: Dictionary, o: Dictionary) -> void:
	var st: Dictionary = state.stream
	var to := str(o.get("to", ""))
	var key := str(o.get("cross", ""))
	var at: Vector2i = o.pos + Vector2i(int(st.ox), int(st.oy))
	var leaving := Realms.fey(st) and to == ""
	var spent := int(state.get("clock", 0)) - int(st.get("fey_in", state.get("clock", 0)))
	engine.pass_time(Feywild.CROSS_ROUNDS)
	var res: Dictionary = MapStream.relocate(engine, at, to)
	_stream_apply(res, engine.events, true)
	st.seen_region = ""
	st.seen_road = ""
	st.seen_town = ""
	Realms.mark_found(st, key)
	var who := str(c.get("name", "The party"))
	if to == "feywild":
		Feywild.entered(state)
		engine.log_line("[color=#d8b8ff][b]🍄 %s leads the party through %s, into the Feywild.[/b] The same land, but brighter and wilder: the colours too deep, the flowers too large, music just out of hearing. Danger is one higher here than in the world.[/color]" % [
			who, "the moon-gate" if str(o.k) == "moon_gate" else "the fairy ring"])
	else:
		engine.log_line("[color=#d8b8ff][b]🍄 %s leads the party back through %s into the world.[/b][/color]" % [who, "the moon-gate" if str(o.k) == "moon_gate" else "the ring"])
		if leaving:
			st.erase("fey_in")
			var pcs: Array = engine.all_combatants().filter(func(x): return str(x.get("team", "")) == "party" and str(x.get("kind", "")) == "pc" and engine.alive(x))
			for line in Feywild.warp(engine, pcs, spent):
				engine.log_line(line)
	_realm_light()
	_save_dirty = true

## Take the party to plane `to` by `how` (armory chat 13: a portal, the Cubic Gate, the Amulet of the Planes): the map
## is made afresh round the same square in that realm (anywhere in it when `random`), and the light is the realm's.
## A game that isn't in Adventure mode with realms: the DM sets the scene. `gate`: the portal used (it closes; a Well
## of Many Worlds comes back to its owner).
func _plane_go(c: Dictionary, to: String, how: String, random: bool, gate: Dictionary = {}) -> void:
	var who := str(c.get("name", "The party"))
	var where: String = str(Inventory.WM.PLANES.get(to, ["somewhere"])[0])
	if not gate.is_empty():
		Inventory.WM.gate_used(engine, gate)
		if gate in MapObjects.list(state):
			MapObjects.remove(engine, gate)
	if not Adventure.on(state) or not Realms.on(state.get("stream", {})):
		engine.log_line("[color=#c9b8ff][b]✨ %s and the party are carried to %s by %s.[/b] (The DM sets the scene there.)[/color]" % [who, where, how])
		_save_dirty = true
		return
	var st: Dictionary = state.stream
	var at: Vector2i = c.pos + Vector2i(int(st.ox), int(st.oy))
	if random:
		at += Vector2i(randi_range(-400, 400), randi_range(-400, 400))
	var leaving_fey := Realms.fey(st) and to != "feywild"
	var spent := int(state.get("clock", 0)) - int(st.get("fey_in", state.get("clock", 0)))
	if to == "underdark" and not Realms.underground(st):
		st.surface_light = str(state.get("light", "bright"))
	var res: Dictionary = MapStream.relocate(engine, at, to)
	_stream_apply(res, engine.events, true)
	st.seen_region = ""
	st.seen_road = ""
	st.seen_town = ""
	if to == "feywild":
		Feywild.entered(state)
	engine.log_line("[color=#c9b8ff][b]✨ %s and the party are carried by %s to %s%s.[/b][/color]" % [who, how, where, " (somewhere far from where they meant)" if random else ""])
	if leaving_fey:
		st.erase("fey_in")
		var pcs: Array = engine.all_combatants().filter(func(x): return str(x.get("team", "")) == "party" and str(x.get("kind", "")) == "pc" and engine.alive(x))
		for line in Feywild.warp(engine, pcs, spent):
			engine.log_line(line)
	_realm_light()
	_save_dirty = true

## A unicorn that fought beside the party, its attackers gone: it stands in its glade again, to be talked to.
func _unicorn_calm(u: Dictionary) -> void:
	var st: Dictionary = state.stream
	var site := Sites.by_key(st, str(u.get("unicorn", "")))
	var at: Vector2i = u.pos
	_remove_creature(u)
	if site.is_empty() or not MapObjects.at(state, at).is_empty():
		return
	var o := MapObjects.make("unicorn", at, EngineBase.FLOOR, {"name": str(site.get("unicorn", "The unicorn")), "nid": Sites.nid_of(site, "unicorn"), "role": "unicorn",
		"greet": "The unicorn stands quiet in its glade, unhurt. It watches you with something like gratitude.", "icon": "horse", "color": "#f4f4ff"})
	o.id = engine.new_id("o")
	state.cells[at.y * int(state.w) + at.x] = EngineBase.WALL
	MapObjects.list(state).append(o)

## Creatures the Feywild's sites asked for (a hunted unicorn turns on the party): each where its object stood.
func _fey_spawns() -> void:
	for f in Feywild.take_spawns(state):
		var at: Vector2i = f.pos
		var ob := MapObjects.at(state, at)
		if not ob.is_empty():
			MapObjects.list(state).erase(ob)
			state.cells[at.y * int(state.w) + at.x] = EngineBase.FLOOR
		var cid := add_monster(str(f.mid), at)
		if cid == "":
			continue
		var u := engine.C(cid)
		u.name = str(f.get("name", u.name))
		u.unicorn = str(f.get("unicorn", ""))
		u.hunted = true
		if not u.get("tags", null) is Dictionary:
			u.tags = {}
		u.tags.stealth_adv = true   # a native of its domain hides with advantage

## The light of the realm the party is in: dark below the surface; back on the surface, the time of day's (when
## the calendar sets the light) or whatever it was before the party went down.
func _realm_light() -> void:
	var st: Dictionary = state.stream
	var cal = state.get("cal", null)
	if Realms.underground(st):
		state.light = "dark"
		return
	if cal is Dictionary and cal.get("light", false):
		cal.erase("lit")
		state.light = Feywild.adjust_light(engine, GameCalendar.day_light(state))
		cal.lit = state.light
	elif str(st.get("surface_light", "")) in Lighting.AMBIENTS:
		state.light = str(st.surface_light)
	st.erase("surface_light")

## Trouble on the road: a band that fits the place, a little way off along the road, and the fight begins.
func _travel_ambush(at: Vector2i, trip: String) -> void:
	var st: Dictionary = state.stream
	var wp := at + Vector2i(int(st.ox), int(st.oy))
	var ck := Vector2i(floori(float(wp.x) / MapStream.CHUNK), floori(float(wp.y) / MapStream.CHUNK))
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var cfg: Dictionary = Adventure.foe_config(st, ck, rng)
	Sites.fit_config(st, ck, cfg)
	var picks: Array = EncounterBuilder.build(cfg, rng).get("picks", [])
	var ids: Array = []
	if not picks.is_empty():
		var probe0 := CombatantFactory.from_monster("probe", str(picks[0].mid))
		var anchor := Vector2i(-1, -1)
		for tries in 80:
			var rad := rng.randi_range(7, 11) if tries < 50 else rng.randi_range(4, 7)
			var ang := rng.randf() * TAU
			var p := at + Vector2i((Vector2(cos(ang), sin(ang)) * rad).round())
			if engine.in_bounds(p) and engine.cell(p) == EngineBase.FLOOR and _fits(probe0, p, "", true) and MapObjects.at(state, p).is_empty():
				anchor = p
				break
		if anchor.x < 0:
			anchor = _fit_near(probe0, at + Vector2i(6, 0))
		var i := 0
		for pk in picks:
			for n in int(pk.count):
				var probe := CombatantFactory.from_monster("probe", str(pk.mid))
				var spot := _fit_near(probe, anchor + Vector2i((i % 4) * 2 - 3, (i / 4) * 2 - 1))
				i += 1
				if not _fits(probe, spot, "", true) or not MapStream.medium_ok(engine, probe, spot):
					continue
				var mc: Dictionary = engine.C(add_monster(str(pk.mid), spot))
				if mc.is_empty():
					continue
				mc.group = "road%d" % int(state.get("clock", 0))
				ids.append(str(mc.id))
	if ids.is_empty():
		engine.log_line("[color=#a59cb5]🛣 Something moves off the road ahead, then thinks better of it. You walk on, but the day is gone: you stop here (%s).[/color]" % trip)
		return
	var names := {}
	for id in ids:
		names[str(engine.C(id).name)] = true
	engine.log_line("[color=#ff9c8f][b]⚔ Trouble on the road![/b] %s (%s along the way): %s.[/color]" % ["You're stopped", trip, ", ".join(names.keys())])
	engine.events.append({"t": "cal_alert", "text": "Trouble on the road!", "kind": "arrive"})
	var only: Array = ids.duplicate()
	for c in engine.all_combatants():
		if c.get("team", "") == "party" and c.has("pos") and engine.alive(c):
			only.append(str(c.id))
	engine.start_combat([], only)
	_ai_hold = {}
	_maybe_run_ai.call_deferred()

## Every player character on the map is down or dead.
func _party_fallen() -> bool:
	var pcs: Array = engine.all_combatants().filter(func(c): return c.kind == "pc" and c.team == "party")
	return not pcs.is_empty() and pcs.all(func(c): return c.get("dead", false) or int(c.hp) <= 0)

# ================================================================ the newer peoples' towns (TownRules)

## Start an orc pit bout: character `c` pays `stake` gp and steps into pit boss `o`'s pit, and one of the
## stronghold's fighters (TownRules.pit_opponent) steps in against them. Only the two of them fight.
func _start_bout(c: Dictionary, o: Dictionary, stake: int) -> void:
	var st: Dictionary = state.stream
	var pit := Rect2i(int(o.pit[0]) - int(st.ox), int(o.pit[1]) - int(st.oy), int(o.pit[2]), int(o.pit[3]))
	var spots := TownRules.pit_spots(pit)
	var opp := TownRules.pit_opponent(int(c.get("level", 1)))
	Inventory.pay(c, stake * 100)
	c.gear_dirty = true
	var mine: Vector2i = spots[0] if engine.creature_at(spots[0]).is_empty() or engine.creature_at(spots[0]).id == c.id else engine._free_cell_near(spots[0])
	var from: Vector2i = c.pos
	c.pos = mine
	var fpos: Vector2i = spots[1] if engine.creature_at(spots[1]).is_empty() else engine._free_cell_near(spots[1])
	var fid := add_monster(str(opp.mid), fpos)
	var f: Dictionary = engine.C(fid)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(state.get("clock", 0)), str(c.id), "bout"])
	f.name = "%s the %s" % [NameGen.first_name(rng, "orc"), str(opp.title).capitalize()]
	f.bout = true
	f.bout_vs = str(c.id)
	if float(opp.hp_mult) > 1.0:
		f.max_hp = int(round(int(f.max_hp) * float(opp.hp_mult)))
		f.hp = int(f.max_hp)
	f.ac = int(f.ac) + int(opp.ac_up)
	for a in f.get("attacks", []):
		a.to_hit = int(a.get("to_hit", 0)) + int(opp.hit_up)
	state.bout = {"pc": str(c.id), "foe": fid, "stake": stake, "pit": TownRules.pit_key(o), "npc": str(o.get("nid", "")), "from": [from.x, from.y]}
	engine.log_line("[color=#ffd166]🥊 %s puts down %d gp and steps into the pit. %s steps in to meet them. The crowd roars![/color]" % [str(c.name), stake, str(f.name)])
	engine.log_line("[color=#a59cb5]Nobody dies in the pit: whoever drops is knocked out. Win, and %s pays back %d gp.[/color]" % [Quests.npc_name(o), stake * 2])
	engine.start_combat([], [str(c.id), fid])
	_ai_hold = {}
	_maybe_run_ai.call_deferred()

## Settle a pit bout once one side is down (or the fight was called off): the winnings, the loser brought round
## at 1 hit point, the pit fighter gone. True while a bout is on (the usual victory check doesn't apply).
func _bout_check() -> bool:
	var b: Dictionary = state.get("bout", {})
	if b.is_empty():
		return false
	var c: Dictionary = engine.C(str(b.pc))
	var f: Dictionary = engine.C(str(b.foe))
	var c_down: bool = c.is_empty() or c.get("dead", false) or int(c.get("hp", 0)) <= 0
	var f_down: bool = f.is_empty() or f.get("dead", false) or int(f.get("hp", 0)) <= 0
	if not c_down and not f_down and state.in_combat:
		return true
	var stake := int(b.get("stake", 0))
	if state.in_combat:
		engine.end_combat()
	if not c.is_empty():
		if f_down and not c_down:
			Inventory.give_coins(c, {"gp": stake * 2})
			c.gear_dirty = true
			engine.log_line("[color=#7fdc7f][b]🥊 %s wins the bout![/b] The crowd stamps and howls. %d gp in winnings.[/color]" % [str(c.name), stake * 2])
			engine.sfx("victory")
		elif c_down:
			engine.log_line("[color=#ff9c8f][b]🥊 %s is knocked out.[/b] The pit keeps the %d gp stake. A bucket of water later, they come round.[/color]" % [str(c.name), stake])
		else:
			Inventory.give_coins(c, {"gp": stake})
			c.gear_dirty = true
			engine.log_line("[color=#a59cb5]🥊 The bout is called off: %s gets the %d gp stake back.[/color]" % [str(c.name), stake])
		# Brought round: up at 1 hit point, no longer unconscious.
		if int(c.get("hp", 0)) <= 0 and not c.get("dead", false):
			c.hp = 1
			c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			engine.remove_effects_where(c, func(e): return str(e.get("cond", "")) == "unconscious")
		var bl: Dictionary = state.stream.get("bouts", {}) if state.stream.get("bouts", null) is Dictionary else {}
		var pk: Dictionary = bl.get(str(b.get("pit", "")), {})
		pk[str(c.id)] = GameCalendar.day(state)
		bl[str(b.get("pit", ""))] = pk
		state.stream.bouts = bl
	if not f.is_empty():
		state.combatants.erase(str(f.id))
	state.erase("bout")
	return true

## A gnome master tinker teaches character `c` tool `tool`: 25 gp when it starts, then ten days on the calendar
## (cut short by a raid or boss falling due: the days done are kept), and the tool goes on the sheet.
func _train(c: Dictionary, o: Dictionary, tool: String) -> void:
	GameCalendar.ensure(state)
	var sh: Dictionary = _sheet_of(c)
	var done := TownRules.trained_days(c, tool)
	if done == 0:
		Inventory.pay(c, TownRules.TRAIN_GP * 100)
	var left := TownRules.TRAIN_DAYS - done
	var cut: int = GameCalendar.due_within(state, left * GameCalendar.DAY)
	var n := left if cut < 0 else mini(left, cut / GameCalendar.DAY)
	var from: String = GameCalendar.time_text(state)
	engine.pass_time(n * GameCalendar.DAY)
	done += n
	var learned := done >= TownRules.TRAIN_DAYS
	if learned:
		c.erase("training")
		var ct: Array = c.get("tools", []).duplicate()
		if not tool in ct:
			ct.append(tool)
		c.tools = ct
	else:
		c.training = {"tool": tool, "days": done}
	if not sh.is_empty():
		if learned:
			sh.erase("training")
			var own: Array = (sh.get("tools", []) as Array).duplicate() if sh.get("tools", null) is Array else []
			if not tool in own:
				own.append(tool)
			sh.tools = own
		else:
			sh.training = c.training.duplicate()
	_commit_gear(c)
	if learned:
		engine.log_line("[color=#c8a0ff]🔧 %s trains with %s and learns %s (%s → %s, day %d).[/color]" % [str(c.name), Quests.npc_name(o),
			Crafting.tool_name(tool), from, GameCalendar.time_text(state), GameCalendar.day(state)])
	else:
		engine.log_line("[color=#c8a0ff]🔧 %s trains with %s for %d day%s: %d of %d days of %s done (%s → %s, day %d).[/color]" % [str(c.name), Quests.npc_name(o),
			n, "" if n == 1 else "s", done, TownRules.TRAIN_DAYS, Crafting.tool_name(tool), from, GameCalendar.time_text(state), GameCalendar.day(state)])
		engine.log_line("[color=#ff9c8f][b]The training is cut short![/b] Something is coming. Come back to finish it.[/color]")

## The whole party has fallen on an Adventure map: the game stops until the host loads the last save (or, as
## DM, carries on: adv_continue).
func _game_over() -> void:
	if state.get("adv_over", false):
		return
	state.adv_over = true
	if state.in_combat:
		engine.end_combat()
	engine.log_line("[color=#ff5050][b]☠ Game over. The whole party has fallen.[/b][/color]")
	engine.log_line("[color=#a59cb5]%s[/color]" % ("Load the last save to try again: in Adventure mode the game isn't saved during a fight, so it picks up before this one." if campaign_name != ""
		else "This game isn't saved. Host a game under a name to have it saved, so a party wipe can be tried again."))
	engine.sfx("defeat")

## The host loads the last save after a game over. Players' characters come back to the players still here.
func adventure_reload(note := "") -> bool:
	if not is_server() or campaign_name == "":
		return false
	var nm := campaign_name
	for c in engine.all_combatants():
		state.combatants.erase(c.id)
	state.in_combat = false
	state.order = []
	state.erase("fight_only")
	state.erase("adv_over")
	sheets = {}
	open_campaign(nm)
	for peer in players:
		var pname := str(players[peer].get("name", ""))
		for e in roster.values():
			if pname != "" and str(e.get("player", "")) == pname and _pc_on_map(str(e.id)).is_empty():
				_roster_enter(e, int(peer))
	engine.log_line("[color=#ffd166]%s[/color]" % (note if note != "" else "⟲ The last save of \"%s\" is loaded. Try again!" % nm))
	_broadcast_sheets()
	_broadcast(engine.events)
	return true

## Everything the UI wants to do goes through here.
func request(req: Dictionary) -> void:
	if is_server():
		_handle(1, req)
	else:
		_rpc_request.rpc_id(1, req)

# ================================================================ server logic

func can_control(peer: int, c: Dictionary) -> bool:
	return not c.is_empty() and (peer == 1 or int(c.owner) == peer)

func add_character(ch: Dictionary, owner: int, at = null) -> String:
	var cid = engine.new_id("p")
	ch = Progression.strip_history(ch)
	# Sheets from before inventories get their class and background starting gear (Inventory.ensure).
	Inventory.ensure(ch)
	PortraitTemplates.apply_default(ch)  # no portrait yet: its class icon
	if str(ch.get("id", "")) == "":
		ch.id = CharacterStore.new_id()  # so its progress can be saved later
	if _roster_on():
		if not _pc_on_map(str(ch.id)).is_empty():
			# A second copy of a character already in play is a character of its own in the campaign.
			ch.id = CharacterStore.new_id()
		elif roster.has(str(ch.id)):
			# It has been in this game before: it comes back as it left, with this sheet's build.
			var back := _roster_enter(roster[str(ch.id)], owner, at)
			_merge_build(engine.C(back), ch)
			return back
	for k in ["xp", "level_cap"]:
		if not ch.has(k):
			ch[k] = 0
	sheets[cid] = ch
	var c = CombatantFactory.from_character(cid, ch, owner)
	c.pos = at if at is Vector2i else _spawn_cell()
	state.combatants[cid] = c
	# (A fight of some creatures only, on an Adventure map: newcomers join when they come into sight of it.)
	if state.in_combat and not state.get("fight_only", false):
		_join_initiative(c)
	return cid

func add_monster(mid: String, at: Vector2i) -> String:
	var cid = engine.new_id("m")
	var c = CombatantFactory.from_monster(cid, mid)
	c.pos = at
	# Number duplicates: "Goblin 2", "Goblin 3"... never reusing a name still on the map (hidden ones included).
	var taken := {}
	for o in engine.all_combatants() + state.get("reserve", {}).values():
		taken[str(o.name)] = true
	for e in state.get("stream", {}).get("parked", []):
		taken[str(e.c.get("name", ""))] = true
	if taken.has(c.name):
		var base: String = c.name
		var n := 2
		while taken.has("%s %d" % [base, n]):
			n += 1
		c.name = "%s %d" % [base, n]
	state.combatants[cid] = c
	if state.in_combat and not state.get("fight_only", false):
		_join_initiative(c)
	return cid

func _join_initiative(c: Dictionary) -> void:
	# A controlled mount has no turn of its own (PHB p.198): its rider joins, and it moves on the rider's turn.
	if engine.is_controlled_mount(c):
		c = engine.rider_of(c)
		if c.id in state.order:
			return
	c.turn = engine.new_turn(c)
	c.init = int(Dice.roll_d20(0, c.get("tags", {}).has("halfling_lucky")).roll) + int(c.init_bonus)
	var idx: int = state.order.size()
	for i in state.order.size():
		if int(engine.C(state.order[i]).get("init", 0)) < c.init:
			idx = i
			break
	state.order.insert(idx, c.id)
	if idx <= state.turn:
		state.turn += 1
	engine.log_line("%s joins the fight (initiative %d)." % [engine.nm(c), c.init])
	# Guidance on that initiative roll: asked once the request is through (_init_offer_next).
	if engine.guidance_offer(c):
		state.init_offers = state.get("init_offers", []) + [str(c.id)]

func _spawn_cell() -> Vector2i:
	for p in state.get("spawns", []):
		if engine.creature_at(p).is_empty() and not engine.blocks_move(p):
			return p
	return engine._free_cell_near(Vector2i(2, 2))

func _handle(peer: int, req: Dictionary) -> void:
	if str(req.get("type", "")) == "fix_choice":
		_answer_fix(peer, req)
		return
	if peer == 1 and not _edit.is_empty():
		var typ := str(req.get("type", ""))
		if typ in BACKSTAGE_EDIT:
			_handle_backstage(req)
			return
		if typ in BACKSTAGE_REFUSE:
			status.emit("You're editing %s backstage. Go back to the party (↩ on the banner) to do that." % str(_edit.state.name))
			return
	# Adventure mode, game over: the table waits for the host (load the last save, or carry on as DM).
	if state.get("adv_over", false) and peer != 1:
		_tell(peer, "Game over: the host can load the last save.")
		return
	if not state.get("pending_fix", {}).is_empty():
		return  # a player is deciding whether to use an ability: the game waits for the answer
	# Undo: keep the state this request starts from (not again when it is re-run after a question's answer).
	if not _fix_replaying:
		_undo_mark(peer, req)
	_fix_begin(func(): _handle(peer, req))
	engine.dm_choose = not Adventure.on(state) or admin_mode   # a DM picks what a Bag of Beans grows (armory chat 13)
	_in_handle = true
	var memo_was := engine.memo_suspend()
	var before: Dictionary = _undo_open
	var seq := _undo_seq
	_errors.begin()
	_handle_op(peer, req)
	var broke := _errors.end()
	_in_handle = false
	engine.memo_resume(memo_was)
	engine.fix_ask = false
	if broke > 0:
		_roll_back(peer, req, before, seq)
	_undo_discard()

## A request hit a script error part way through (ErrorWatch): put the game back as it was before it, using
## the copy undo keeps, so nobody is left with half a move or half an attack.
func _roll_back(peer: int, req: Dictionary, before: Dictionary, seq: int) -> void:
	var typ := str(req.get("type", ""))
	var who := "you" if peer == 1 else str(players.get(peer, {}).get("name", "a player"))
	if not before.has("state"):
		status.emit("⚠ Something went wrong in the game while handling \"%s\" from %s (%s). It couldn't be undone by itself: check the map, and use Undo if it looks wrong." % [typ, who, _errors.last])
		return
	while not _undo.is_empty() and int(_undo[-1].get("id", -1)) > seq:
		_undo.pop_back()
	_restore(before.state.duplicate(true))
	sheets = before.sheets.duplicate(true)
	_undo_open = {}
	engine.fix_wait = {}
	status.emit("⚠ \"%s\" from %s hit an error in the game (%s), so it was undone: nothing changed." % [typ, who, _errors.last])
	if peer != 1:
		_tell(peer, "That didn't work: something went wrong in the DM's game, so nothing changed.")
	_broadcast([])
	_broadcast_sheets()

# ================================================================ roll-fixing choices
# Lucky, Indomitable and friends are the player's call (see EngineBase.FIX_NAMES). The engine resolves a
# whole request in one go, so it can't stop in the middle of a roll to ask. Instead the server keeps a
# snapshot of the state and the dice before each request. When a player's character is about to use one of
# these abilities and has no answer yet, the engine notes the question and carries on; `_broadcast` then
# throws that run away, restores the snapshot and shows the question. The answer is added to the ones
# already given and the request is run again from the same snapshot with the same dice, so every roll comes
# out the same until the question is reached, where the answer now decides what happens.

func _fix_begin(redo: Callable) -> void:
	engine.fix_ask = false
	engine.fix_wait = {}
	engine.fix_n = 0
	var fresh := _snap_fresh
	_snap_fresh = {}
	if _fix_replaying:
		_fix_replaying = false
		engine.fix_answers = _fix_answers
		engine.fix_mutes = _fix_mutes
		engine.fix_ask = true
		return
	engine.fix_answers = []
	engine.refresh_reactions()
	# Monsters the game plays spend their legendary actions by themselves (CombatEngine._legendary_window).
	state.legendary_auto = auto_monsters
	_fix_answers = []
	_fix_mutes = {}
	engine.fix_mutes = _fix_mutes
	_fix_snap = {}
	_fix_redo = redo
	if not is_server() or not engine.fix_any_manual():
		return
	# The copy undo has just kept is the same state: it serves here too (copies are never changed, see _state_copy).
	_fix_snap = fresh if not fresh.is_empty() else _state_copy()
	_fix_rng = {"seed": Dice.rng.seed, "state": Dice.rng.state, "rigged": Dice.rigged.duplicate(true)}
	_fix_gseed = randi()
	seed(_fix_gseed)  # the few spots that use the global random numbers replay the same way
	engine.fix_ask = true

## The run just finished stopped at a question: undo it and ask.
func _fix_ask_player() -> void:
	var w: Dictionary = engine.fix_wait
	engine.fix_wait = {}
	engine.fix_ask = false
	var snap: Dictionary = _fix_snap.duplicate(true)
	state.clear()
	for k in snap:
		state[k] = snap[k]
	Dice.rng.seed = int(_fix_rng.seed)
	Dice.rng.state = int(_fix_rng.state)
	Dice.rigged = _fix_rng.get("rigged", {}).duplicate(true)   # tests' fixed dice replay the same way too
	seed(_fix_gseed)
	_fix_answers = w.answers
	engine.events = []
	state.pending_fix = {"id": "%s_%d" % [engine.new_id("fix"), (w.answers as Array).size()], "cid": w.cid, "key": w.key, "title": w.title, "detail": w.detail}
	if w.has("options"):
		state.pending_fix.options = w.options

## The answer to the open question: {"use": bool}, or {"value": n} when it offered choices (0 = no). With
## {"never": true} the answer is no and the ability is switched off for that character from here on; with
## {"always": true} it is yes, and the game uses it by itself from here on (automatic, as for monsters).
func _answer_fix(peer: int, req: Dictionary) -> void:
	var p: Dictionary = state.get("pending_fix", {})
	if p.is_empty() or str(req.get("id", "")) != str(p.id):
		return
	if not can_control(peer, engine.C(str(p.cid))):
		return
	if p.get("init", false):
		_answer_init_guidance(p, req)
		return
	if not _fix_redo.is_valid():
		return
	var never: bool = bool(req.get("never", false))
	var always: bool = bool(req.get("always", false)) and not never
	var ans: Variant = (bool(req.get("use", false)) or always) and not never
	if p.has("options"):
		var v: int = 0 if never else int(req.get("value", 0))
		if always and v == 0:
			v = int(p.options[0][1])
		ans = v if (p.options as Array).any(func(o): return int(o[1]) == v) else 0
	state.erase("pending_fix")
	_fix_answers = _fix_answers.duplicate()
	_fix_answers.append(ans)
	if never:
		_fix_mutes["%s|%s" % [str(p.cid), str(p.key)]] = _fix_answers.size()
	elif always:
		_fix_mutes["%s|%s|auto" % [str(p.cid), str(p.key)]] = _fix_answers.size()
	_fix_replaying = true
	_fix_redo.call()

## The request is through: an ability a player switched off from its question stays off (c.toggles.auto_fix,
## and the sheet); one they told to go ahead without asking stays automatic.
func _fix_keep_mutes() -> void:
	var changed := false
	for mk in _fix_mutes:
		var parts: PackedStringArray = str(mk).split("|")
		var c: Dictionary = engine.C(parts[0])
		var want := "auto" if parts.size() > 2 and parts[2] == "auto" else "never"
		if c.is_empty() or parts.size() < 2 or EngineBase.fix_mode(c, parts[1]) == want:
			continue
		_set_fix_mode(c, parts[1], want)
		if want == "auto":
			engine.log_line("[color=#a59cb5]%s will use %s by itself from now on, without asking (🎲 menu to be asked again).[/color]" % [c.name, EngineBase.FIX_NAMES.get(parts[1], parts[1])])
		else:
			engine.log_line("[color=#a59cb5]%s won't be asked about %s again (🎲 menu to turn it back on).[/color]" % [c.name, EngineBase.FIX_NAMES.get(parts[1], parts[1])])
		changed = true
	if changed:
		_broadcast_sheets()

## Guidance on initiative (EngineBase.init_defer): ask the next player who could add Guidance to the
## initiative they just rolled (as RAW allows, after seeing the d20). Once nobody is left to ask, the first turn
## of a fight that was waiting for the answers begins. True when that first turn just began.
func _init_offer_next() -> bool:
	if not state.get("pending_fix", {}).is_empty():
		return false
	if not state.in_combat:
		state.erase("init_offers")
		state.erase("init_hold")
		return false
	var offers: Array = state.get("init_offers", [])
	while not offers.is_empty():
		var c: Dictionary = engine.C(str(offers.pop_front()))
		if c.is_empty() or not engine.guidance_offer(c) or not str(c.id) in state.order:
			continue
		state.init_offers = offers
		state.pending_fix = {"id": engine.new_id("fix"), "cid": str(c.id), "key": "guidance", "init": true,
			"title": "%s: use %s?" % [c.name, EngineBase.FIX_NAMES["guidance"]],
			"detail": "%s rolled %d for initiative. Add Guidance (+1d4)? The cantrip ends." % [c.name, int(c.get("init", 0))]}
		return false
	state.erase("init_offers")
	if state.get("init_hold", false):
		state.erase("init_hold")
		if not state.order.is_empty():
			engine.begin_first_turn()   # the lair acts first on initiative count 20
			return true
	return false

## The answer to an initiative Guidance question (see _init_offer_next).
func _answer_init_guidance(p: Dictionary, req: Dictionary) -> void:
	state.erase("pending_fix")
	engine.events = []
	var c: Dictionary = engine.C(str(p.cid))
	if not c.is_empty():
		if bool(req.get("never", false)):
			_set_fix_mode(c, "guidance", "never")
			engine.log_line("[color=#a59cb5]%s won't be asked about Guidance again (🎲 menu to turn it back on).[/color]" % c.name)
			_broadcast_sheets()
		elif bool(req.get("use", false)) and engine.has_tag(c, "guidance") and str(c.id) in state.order:
			var g: int = engine._spend_guidance(c)
			engine.raise_initiative(c, g)
			engine.log_line("%s adds Guidance to initiative: now [b]%d[/b]." % [engine.nm(c), int(c.init)])
	_broadcast(engine.events)

func _set_fix_mode(c: Dictionary, fid: String, mode: String) -> void:
	var af: Dictionary = c.toggles.get("auto_fix", {})
	af[fid] = EngineBase.fix_mode_value(mode)
	c.toggles["auto_fix"] = af
	if sheets.has(c.id):
		sheets[c.id].auto_fix = af.duplicate()
		_store_for_owner(c, sheets[c.id], "", {})

func _handle_op(peer: int, req: Dictionary) -> void:
	engine.events = []
	_dm_notes = []
	var dm = peer == 1
	var typ: String = req.get("type", "")
	var c = engine.C(req.get("cid", ""))
	match typ:
		"move":
			if can_control(peer, c):
				# Adventure mode: a party member outside the fight walks freely, until it's seen and joins.
				var outside: bool = _outside_fight(c)
				var free: bool = (dm and (not state.in_combat or req.get("free", false))) or outside
				if state.in_combat and not free and not engine.is_turn_of(c):
					return
				# Endless map: a party creature walking toward an edge finds the ground there already made
				# (rather than the edge coming into view on the way and the ground popping in afterwards).
				var to: Vector2i = req.to
				if not _backstage and c.get("team", "") == "party" and MapStream.enabled(state):
					to += _stream_update(engine.events, [to])
				var place: bool = dm and bool(req.get("free", false))
				var ev0: int = engine.events.size()
				# Armory chat 5: aboard a boat or ship, a click on open water sails it there (Hauling).
				var sailed: bool = not place and Hauling.sail_request(engine, c, to)
				if not sailed and engine.move(c, to, free, place) and not place:
					# Marching order: whoever follows this creature walks after it (and their followers after them).
					Follow.after_party_move(engine, c, Follow.walked_since(engine, c, ev0), func(x): return can_control(peer, x))
					# Carts and wagons roll after the animals pulling them; a floating disk keeps up with its caster.
					var haul: Dictionary = Hauling.after_moves(engine, ev0)
					# Walking outside a fight takes time (see GameCalendar.walk); a wagon in the woods takes twice as long.
					if not state.in_combat:
						_walk_time(ev0, haul)
		"use_object":
			# Polish chat 1, one verb per object: {cid, aid, at: the object's square, walk}. Out of a fight (or for a
			# party member outside it) with walk, a creature out of reach walks up to the thing first. Opening
			# from the map fills the loot window instead of the pack ({"window": true} on the action).
			if not can_control(peer, c):
				return
			if not _use_object(peer, c, req):
				return
		"follow":
			# Follow another creature on your side when it walks outside combat (cid follows "leader"; no leader stops).
			if can_control(peer, c):
				var why: String = Follow.set_follow(engine, c, engine.C(str(req.get("leader", ""))), int(req.get("gap", 10)))
				if why != "":
					_tell(peer, why)
					return
		"stay":
			# {cid, on}: this creature stays put while the party walks on (off: it comes along again).
			if can_control(peer, c):
				Follow.set_stay(engine, c, bool(req.get("on", true)))
		"party_follow":
			# {on}: the party tags along behind whoever walks (Follow.party_on). A table setting: the DM's call.
			if dm:
				state.party_follow = bool(req.get("on", true))
				engine.log_line("[color=#a59cb5]%s[/color]" % ("The party keeps together: whoever you walk leads, and the others come along behind." \
					if state.party_follow else "The party no longer keeps together by itself: each hero walks alone unless it follows someone."))
		"form_column":
			# Line up your side behind this creature (the creatures you control, nearest first, or in "order").
			if can_control(peer, c):
				var ids: Array = []
				for o in engine.all_combatants():
					if o.id != c.id and can_control(peer, o):
						ids.append(str(o.id))
				var order: Array = []
				for id in req.get("order", []):
					if str(id) in ids:
						order.append(str(id))
				if order.is_empty():
					var mine: Array = Follow.column_candidates(engine, c).filter(func(o): return str(o.id) in ids)
					for o in mine:
						order.append(str(o.id))
				if Follow.form_column(engine, c, int(req.get("gap", 10)), order).is_empty():
					_tell(peer, "Nobody on %s's side to line up behind it." % c.name)
					return
		"action":
			if can_control(peer, c):
				# Adventure mode: acting brings a party member outside the fight into it (then it waits for its turn).
				if _outside_fight(c):
					_join_initiative(c)
					_tell(peer, "%s joins the fight: wait for its turn." % c.name)
				else:
					# A player acting for themselves is asked about on-hit choices (Divine Smite...).
					engine.interactive = not _should_auto(c)
					engine.execute(c.id, req.aid, req.get("params", {}))
					engine.interactive = false
		"face":
			# Turn to aim a bullseye lantern (or any beam): free, on your own turn or out of combat.
			if can_control(peer, c) and (dm or not state.in_combat or engine.is_turn_of(c)):
				if not engine.face(c, req.get("to", null)):
					return
		"end_turn":
			var cur = engine.current()
			if can_control(peer, cur):
				engine.end_turn()
		"ai_turn":
			if dm or can_control(peer, engine.current()):
				_run_ai_now(bool(req.get("resources", true)), bool(req.get("move", true)))
				return
		"set_ai":
			if can_control(peer, c):
				c.ai = req.get("on", false)
		"roll":
			# A check or save for one or more creatures. Players may roll for their own characters;
			# only the DM can attach a DC and damage (traps, hazards, spells the engine doesn't run).
			# Anyone may give a roll advantage, disadvantage or a flat modifier; only the DM rolls in secret.
			var who: Array = _targets(req).filter(func(t): return dm or can_control(peer, t))
			if not dm:
				for k in ["dc", "damage", "hidden", "group"]:
					req.erase(k)
			_group_roll(who, req)
		"dm_call_check":
			# The DM calls for a check: each player rolls their own (see "called checks").
			if not dm or not _call_check(req):
				return
		"call_roll":
			if not _call_roll(peer, req):
				return
		"dm_call_close":
			if not dm or not _call_close(str(req.get("id", ""))):
				return
		"dm_contest":
			# A contest between any two creatures (PHB p.174): each rolls its own check, the higher total wins.
			if not dm or not _contest(req):
				return
		"set_sheet":
			_set_sheet(peer, c, req.get("sheet", {}), str(req.get("label", "")))
		"inv":
			_inventory_op(peer, c, req)
		"inv_give":
			_give(peer, c, engine.C(str(req.get("to", ""))), req)
		"stash":
			_stash(peer, c, req)
		"adv_rest":
			# Adventure mode: anyone may call a rest for the party, where no enemy is near (long rests at an inn
			# under the "inn" rule). {"window": true} stops before the end for restcasting, like the DM's rests,
			# and any player with a resting character then finishes it (dm_finish_rest). Without it the rest is
			# over at once.
			if not Adventure.on(state) or (not dm and not can_control(peer, c)):
				return
			var long_r := bool(req.get("long", false))
			var rwhy: String = Adventure.rest_problem(engine, long_r)
			if rwhy == "" and not engine.resting().is_empty():
				rwhy = "A rest is already under way."
			if rwhy != "":
				_tell(peer, rwhy)
				return
			engine.log_line("[color=#c8a0ff]🏕 %s calls for a %s rest.[/color]" % [str(c.get("name", "The party")) if not c.is_empty() else "The party", "long" if long_r else "short"])
			# A raid or the season's boss due before the rest is over: it comes in the middle of it, and the
			# rest is lost (GameCalendar). The party can rest again once it's dealt with.
			var cut: int = GameCalendar.due_within(state, GameCalendar.DAY / 3 if long_r else GameCalendar.HOUR)
			# A sheltered campsite (Sites) hides a short rest from whatever is coming: it arrives afterwards.
			if cut >= 0 and not long_r and Sites.at_camp(state):
				cut = -1
				engine.log_line("[color=#a59cb5]🏕 The camp is well hidden: nothing finds you while you rest.[/color]")
			# Armory chat 28: in the party's own stronghold the garrison keeps watch; whatever comes waits for morning.
			var home: Dictionary = MapObjects.HOLD.party_home(engine)
			if cut >= 0 and not home.is_empty():
				cut = -1
				engine.log_line("[color=#a59cb5]🏰 The garrison of %s keeps watch: you rest undisturbed.[/color]" % str(home.name))
			if cut >= 0:
				engine.pass_time(cut)
				engine.log_line("[color=#ff9c8f][b]Your rest is cut short%s![/b] Something is coming.[/color]" % (
					(" after %s" % GameCalendar.span_text(cut)) if cut > 0 else ""))
			elif bool(req.get("window", false)):
				if long_r:
					engine.begin_long_rest()
				else:
					engine.begin_short_rest()
				_restcast_note(true)
			elif long_r:
				engine.long_rest()
			else:
				engine.short_rest()
			# Armory chat 5: a night out in the wilds with a loaded wagon in camp may bring a thief; a night at the inn
			# costs 5 sp an animal at its stable (Hauling).
			if long_r and cut < 0 and home.is_empty():
				if engine.all_combatants().any(func(p): return str(p.get("team", "")) == "party" and str(p.get("kind", "")) == "pc" and Adventure.at_inn(state, p)):
					Hauling.stable_fees(engine)
				else:
					Hauling.night_watch(engine)
		"adv_wait":
			# Pass time without resting (Adventure mode, or the DM in any game): an hour, or until dawn, noon,
			# dusk or midnight. Like a rest it needs no enemy near, and a raid due on the way cuts it short.
			if not dm and (not Adventure.on(state) or not can_control(peer, c)):
				return
			if state.in_combat:
				_tell(peer, "Not in the middle of a fight.")
				return
			if not engine.resting().is_empty():
				_tell(peer, "Finish the rest first (🌙 Restcasting).")
				return
			if Adventure.on(state):
				var wwhy: String = Adventure.rest_problem(engine, false)
				if wwhy != "":
					_tell(peer, wwhy.replace("rest", "wait"))
					return
			_wait(str(req.get("what", "hour")), str(c.get("name", "")) if not c.is_empty() else "")
		"forage":
			# Food and water (GameCalendar.FOOD): a character spends an hour foraging (DMG p.111).
			if not dm and not can_control(peer, c):
				return
			var fwhy: String = GameCalendar.FOOD.forage_problem(engine, c)
			if fwhy == "" and Adventure.on(state):
				fwhy = Adventure.rest_problem(engine, false).replace("rest", "forage")
			if fwhy == "" and not engine.resting().is_empty():
				fwhy = "Finish the rest first (🌙 Restcasting)."
			if fwhy != "":
				_tell(peer, fwhy)
				return
			var fcut: int = GameCalendar.due_within(state, GameCalendar.HOUR)
			if fcut >= 0:
				_tell(peer, "No time to forage: something is coming.")
				return
			GameCalendar.FOOD.forage(engine, c)
		"half_rations":
			# Food and water: a character eats half a pound a day (half a day without food each day).
			if not dm and not can_control(peer, c):
				return
			if not c.is_empty():
				GameCalendar.FOOD.rec_of(c).half = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]🍞 %s %s.[/color]" % [str(c.get("name", "")), "goes on half rations" if bool(req.get("on", false)) else "eats full rations again"])
		"road_travel":
			# Adventure: take the road to a town the party has been to (Adventure "travelling by road"):
			# {"cid": who sets off (in a town or by a signpost), "to": "cx,cy"}. The whole party goes.
			if not dm and (not Adventure.on(state) or not can_control(peer, c)):
				return
			# Armory chat 28: home to one of the party's strongholds, by road and track.
			if str(req.get("to", "")).begins_with("hold:"):
				_hold_travel(peer, c, str(req.to).substr(5))
				return
			var why := _travel_problem(c)
			if why != "":
				_tell(peer, why)
				return
			var origin: Dictionary = Adventure.travel_origin(state, c)
			var route: Dictionary = {}
			for r in Adventure.travel_options(state.stream, origin):
				if str(r.key) == str(req.get("to", "")):
					route = r
			if route.is_empty():
				_tell(peer, "There's no road from here to a town you've been to by that name.")
				return
			_road_travel(route, str(c.get("name", "")))
		"dm_time":
			# The DM moves the calendar on: {"rounds": n} or {"what": "dawn" / "noon" / "dusk" / "midnight"}.
			if dm and not state.in_combat:
				var n := int(req.get("rounds", 0))
				if str(req.get("what", "")) != "":
					n = _wait_rounds(str(req.what))
				n = clampi(n, 0, GameCalendar.DAY * 30)
				if n > 0:
					GameCalendar.ensure(state)
					var from: String = GameCalendar.time_text(state)
					engine.pass_time(n)
					engine.log_line("[color=#a59cb5]🕰 The DM moves time on by %s (%s → %s, day %d).[/color]" % [GameCalendar.span_text(n), from,
						GameCalendar.time_text(state), GameCalendar.day(state)])
		"dm_cal":
			# Calendar settings: timed challenges on/off, the day-night light, days between raids, season length.
			if dm:
				_calendar_settings(req)
		"dm_event_now":
			# Bring the next raid or the season's boss right now (warning first).
			if dm:
				var cal: Dictionary = GameCalendar.ensure(state)
				var kind := "boss" if str(req.get("kind", "raid")) == "boss" else "raid"
				cal.events = true
				GameCalendar.schedule(state, cal)
				cal["next_" + kind] = int(state.get("clock", 0))
				if state.in_combat:
					_tell(peer, "It comes as soon as this fight is over.")
		"adv_continue":
			# After a game over, the DM carries on (to raise the fallen, say).
			if dm and state.get("adv_over", false):
				state.erase("adv_over")
				engine.log_line("[color=#a59cb5]The DM takes over: the game goes on.[/color]")
		"rest_order":
			# Restcasting window: the order of the character's last hour ({"ids": task ids, first to last}).
			if can_control(peer, c):
				var owhy: String = engine.set_rest_order(c.id, req.get("ids", []))
				if owhy != "":
					_tell(peer, owhy)
					return
		"rest_task":
			# Restcasting window: book time on a downtime task against the character's hour (59:59 at most).
			if can_control(peer, c):
				var why: String = engine.rest_task(c.id, int(req.get("minutes", 0)) * 60 + int(req.get("seconds", 0)), str(req.get("what", "")))
				if why != "":
					_tell(peer, why)
					return
		"craft":
			_craft(peer, c, req)
		"set_auto_fix":
			# Set one ask-first ability (Lucky, Shield...) to "ask" (ask me), "auto" (use it for me) or "never"
			# (switched off). {"on": bool} is the older form: automatic or ask.
			var fid := str(req.get("id", ""))
			if can_control(peer, c) and c.kind == "pc" and EngineBase.FIX_NAMES.has(fid):
				var mode: String = str(req.get("mode", "auto" if bool(req.get("on", false)) else "ask"))
				_set_fix_mode(c, fid, mode if mode in ["ask", "auto", "never"] else "ask")
				_broadcast_sheets()
		"prepare":
			if not _prepare_spells(peer, c, req.get("spells", {})):
				return
		"dm_bean":
			# Armory chat 13: the DM picks (or rolls) what a planted magic bean grows: {id, pick (BEANS index, -1 to roll)}.
			if dm_free(peer) or (dm and not Adventure.on(state)):
				Inventory.WM.dm_bean(engine, str(req.get("id", "")), int(req.get("pick", -1)))
		"undo", "undo_ask", "undo_answer":
			_undo_op(peer, req)
			return
		# ---------------- DM tools
		"dm_scene_add", "dm_scene_copy", "dm_scene_blank", "dm_scene_go", "dm_scene_edit", "dm_scene_set", "dm_scene_move", "dm_scene_remove", "dm_scene_show", "dm_scene_import":
			if dm: _scene_op(req)
		"dm_roster":
			if dm: _roster_op(req)
		"dm_save":
			if dm:
				if campaign_name == "":
					status.emit("A solo game isn't saved. Host a game to have it saved under its name.")
				elif _save_campaign():
					status.emit("Game saved.")
				return
		"dm_advancement":
			if dm and str(req.get("mode", "")) in ["xp", "milestone"]:
				state.advancement = req.mode
				engine.log_line("[color=#ffd166]Advancement: %s.[/color]" % ("experience points" if req.mode == "xp" else "milestones (the DM grants levels)"))
				_broadcast_sheets()
		"dm_xp":
			if dm:
				_award_xp(_pc_targets(req), int(req.get("amount", 0)), req.get("split", false))
		"dm_award_encounter":
			if dm:
				_award_encounter_xp()
		"dm_grant_level":
			if dm:
				_grant_level(_pc_targets(req))
		"dm_downtime":
			if dm:
				_grant_downtime(_pc_targets(req), int(req.get("days", 0)))
		"dm_shop":
			if dm: _set_shop(req)
		"dm_give":
			if dm: _dm_give(_pc_targets(req), req)
		"dm_shop_stock":
			if dm: _shop_stock(req)
		"dm_shop_scrolls":
			if dm: _shop_scrolls(req)
		"dm_split_coins":
			if dm: _split_coins(_pc_targets(req))
		"dm_treasure":
			if dm and Inventory.TREASURE_MODES.any(func(m): return m[0] == str(req.get("mode", ""))):
				state.treasure = str(req.mode)
				engine.log_line("[color=#a59cb5]Treasure on bodies: %s.[/color]" % str(Inventory.TREASURE_MODES.filter(func(m): return m[0] == state.treasure)[0][1]).to_lower())
		"dm_attune_free":
			if dm:
				state.attune_free = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]Attunement: %s.[/color]" % ("the DM allows attuning without a rest" if state.attune_free else "attuning or ending an attunement takes a short rest (DMG)"))
		"dm_loot_spellbooks":
			if dm:
				state.loot_spellbooks = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]Spellbooks: %s.[/color]" % ("a slain wizard-type spellcaster (a mage, an archmage) carries a spellbook with its spells" if state.loot_spellbooks else "found only where the DM puts them"))
		"dm_fabricate_free":
			if dm:
				state.fabricate_free = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]Fabricate: %s.[/color]" % ("the party has raw materials on hand, so it costs nothing" if state.fabricate_free else "raw materials cost half the item's price"))
		"dm_firearms":
			if dm:
				state.firearms = bool(req.get("on", false))
				Inventory.firearms_on = bool(state.firearms)
				engine.log_line("[color=#a59cb5]Firearms and gunpowder: %s.[/color]" % ("on: pistols, muskets, bombs and gunpowder can turn up as loot, and gunsmiths and gnome tinkers may sell them (DMG optional rule)" if state.firearms else "off: none are sold, found or crafted"))
		"world_edit":
			# Armory chat 24: the World Painter in play (host, or a player the host shares it with).
			_world_edit(peer, req)
		"dm_paint_share":
			# Armory chat 24 (poll): the host lets the players use the World Painter on the running world.
			if dm:
				state.paint_share = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]World Painter: %s.[/color]" % ("shared: players can repaint the ground the party has not reached yet" if state.paint_share else "the host's alone"))
		"dm_shop_maps":
			# Armory chat 19 (poll): maps for sale in Adventure towns, on unless the DM turns them off.
			if dm:
				state.shop_maps = bool(req.get("on", true))
				Inventory.maps_on = bool(state.shop_maps)
				engine.log_line("[color=#a59cb5]Maps for sale: %s.[/color]" % ("on: general stores sell maps of the land round their town, which mark it on the 🌍 Map when read" if state.shop_maps else "off: shops stocked from now on sell no maps"))
		"dm_reveal":
			# Armory chat 19 (poll): the DM shows players part of the world on their 🌍 Map, all of it, or takes it back.
			if dm and MapStream.enabled(state):
				var what := str(req.get("op", ""))
				var rr = req.get("rect", null)
				match what:
					"rect":
						if rr is Array and rr.size() >= 4 and int(rr[2]) > 0 and int(rr[3]) > 0:
							if PlanetView.reveal_rect(state.stream, Rect2i(int(rr[0]), int(rr[1]), int(rr[2]), int(rr[3]))):
								engine.log_line("[color=#a59cb5]🌍 The DM shows you part of the map (%d × %d ft).[/color]" % [int(rr[2]) * 5, int(rr[3]) * 5])
					"all":
						PlanetView.reveal_all(state.stream, true)
						engine.log_line("[color=#a59cb5]🌍 The DM shows you the whole map.[/color]")
					"clear":
						PlanetView.reveal_all(state.stream, false)
						engine.log_line("[color=#a59cb5]🌍 The DM takes back the parts of the map shown.[/color]")
		"dm_random_curses":
			# Armory chat 14: the DMG's optional rule, off by default.
			if dm:
				state.random_curses = bool(req.get("on", false))
				Inventory.CS.random_curses_on = bool(state.random_curses)
				engine.log_line("[color=#a59cb5]Random curses: %s.[/color]" % ("on: about 1 found item in 20 that needs attunement is secretly cursed. Identify doesn't show it; the curse wakes when someone attunes" if state.random_curses else "off: only items that are cursed by nature (and those the DM curses) are"))
		"dm_deck":
			# Armory chat 14: the DM lets a declared Deck of Many Things draw happen, or stops it: {id, allow}.
			if dm_free(peer) or (dm and not Adventure.on(state)):
				Inventory.AF.dm_deck(engine, str(req.get("id", "")), bool(req.get("allow", false)))
		"dm_curse_item", "dm_awaken":
			# Armory chat 14: the DM curses (or lifts the curse from) an item, or wakes it as a sentient item: {id, uid, on}.
			if dm_free(peer):
				var holder: Dictionary = engine.C(str(req.get("id", "")))
				var it := Inventory.find(holder, str(req.get("uid", ""))) if not holder.is_empty() else {}
				if not it.is_empty():
					var on := bool(req.get("on", true))
					if typ == "dm_curse_item":
						if on:
							Inventory.CS.curse_entry(it)
						else:
							Inventory.CS.uncurse_entry(it)
							it.erase("att_by")
						engine.log_line("[color=#a59cb5](DM) %s %s.[/color]" % [Inventory.display_name(it, true), ("is now cursed: " + Inventory.CS.curse_text(it.curse)) if on else "is no longer cursed"])
					else:
						Inventory.CS.awaken(it, on)
						engine.log_line("[color=#a59cb5](DM) %s %s[/color]" % [Inventory.display_name(it, true), ("wakes: " + Inventory.CS.describe(it)) if on else "falls silent."])
					holder.gear_dirty = true
		"dm_unknown_items":
			if dm:
				state.unknown_items = bool(req.get("on", true))
				Inventory.identify_on = bool(state.unknown_items)
				engine.log_line("[color=#a59cb5]Found magic items: %s.[/color]" % ("unknown until identified (DMG p.136): a taste names a potion, a short rest spent handling an item or the identify spell names the rest" if state.unknown_items else "named as soon as they're found"))
		"dm_fey_warp":
			if dm:
				state.fey_warp = bool(req.get("on", true))
				engine.log_line("[color=#a59cb5]Feywild time warp: %s.[/color]" % ("leaving the Feywild after a day or more, each character makes a DC 10 Wisdom save, and if anyone fails, the DMG's time warp table decides how much time passed in the world" if state.fey_warp else "off: time in the Feywild runs as it does in the world"))
		"dm_changeable":
			# Armory chat 25 (Building I): walls, trees and rock break, and every change lasts (Breakable). Off: fixed maps.
			if dm:
				state.changeable = bool(req.get("on", true))
				engine.log_line("[color=#a59cb5]Changeable world: %s.[/color]" % ("on: walls, trees and rock can be broken (DMG object rules), and what breaks stays broken" if state.changeable else "off: walls can't be broken and nothing changes for good (crates and doors still break)"))
		"dm_auto_cover":
			if dm:
				state.auto_cover = bool(req.get("on", true))
				engine.log_line("[color=#a59cb5]Cover: %s.[/color]" % ("walls, closed doors and solid objects between an attacker and its target give half or three-quarters cover (DMG p.251)" if state.auto_cover else "only the cover the DM sets by hand counts"))
		"dm_encumbrance":
			if dm and str(req.get("mode", "")) in ["standard", "variant"]:
				state.encumbrance = str(req.mode)
				engine.log_line("[color=#a59cb5]Encumbrance: %s.[/color]" % ("the variant rule (over 5 × STR lb: -10 ft; over 10 × STR: -20 ft and disadvantage on STR, DEX and CON rolls)" if req.mode == "variant" else "the standard rule (only more than 15 × STR lb slows you)"))
		"dm_place_monster":
			if dm and not Data.monster(str(req.mid)).is_empty():
				var hidden: bool = req.get("hidden", false)
				var probe := CombatantFactory.from_monster("probe", str(req.mid))
				if not _fits(probe, req.at, "", true):
					status.emit("There's no room for that creature there.")
					return
				var mid := add_monster(req.mid, req.at)
				var m: Dictionary = engine.C(mid)
				if str(req.get("team", "")) in ["party", "enemy"]:
					m.team = req.team
				if hidden:
					_toggle_hidden(mid)
		"dm_place_character":
			if dm: add_character(req.ch, 1, req.get("at", null))
		"dm_remove":
			if dm:
				for t in _targets(req):
					# In a saved game a player character taken off the map isn't lost: it waits on the away list.
					if _roster_on() and t.kind == "pc" and sheets.has(t.id):
						_send_away(t)
					else:
						_remove_creature(t)
				for id in [req.get("cid", "")] + req.get("cids", []):
					state.get("reserve", {}).erase(str(id))
		"dm_hidden":
			if dm:
				for id in ([req.cid] if req.has("cid") else []) + req.get("cids", []):
					_toggle_hidden(str(id))
		"dm_reveal_all":
			if dm:
				for id in state.get("reserve", {}).keys():
					_toggle_hidden(id)
		"dm_move_hidden":
			if dm and state.get("reserve", {}).has(str(req.get("cid", ""))):
				var h: Dictionary = state.reserve[str(req.cid)]
				if engine.in_bounds(req.to):
					h.pos = req.to
		"dm_cells":
			if dm:
				var solid: bool = int(req.value) in [EngineBase.WALL, EngineBase.PIT]
				var painted := {}
				for p in req.cells:
					# Never wall a creature in: walls and pits skip occupied cells.
					if solid and not engine.creature_at(p).is_empty():
						continue
					engine.set_cell(p, int(req.value))
					painted[p] = true
				# Armory chat 23: on an endless map the DM's terrain stays with the world (DetailPaint).
				DetailPaint.record_cells(engine, painted.keys(), int(req.value))
				# Objects (crates, chests, weak walls...) on repainted cells go with the old terrain.
				state.objects = MapObjects.list(state).filter(func(o): return not painted.has(o.pos))
				# Furniture and other props on repainted cells go with the old terrain.
				if not painted.is_empty() and not state.get("props", []).is_empty():
					state.props = state.props.filter(func(pr):
						for dx in int(pr.get("w", 1)):
							for dy in int(pr.get("h", 1)):
								if painted.has(Vector2i(int(pr.x) + dx, int(pr.y) + dy)):
									return false
						return true)
		"dm_spawn":
			if dm:
				var sp: Array = state.spawns
				if req.at in sp: sp.erase(req.at)
				else: sp.append(req.at)
		"dm_hp":
			if dm:
				var amt: int = req.amount
				# Untyped by default: the DM's number is what the creature takes (no resistance).
				var dtype: String = str(req.get("dtype", "untyped"))
				for t in _targets(req):
					if amt < 0:
						engine.apply_damage(t, [{"amount": -amt, "type": dtype}], {}, {"magic": true})
					elif amt > 0:
						_heal_or_revive(t, amt)
		"dm_set_hp":
			if dm:
				for t in _targets(req):
					_set_hp(t, int(req.hp))
		"dm_fall":
			# The chosen creatures fall {"feet"}: 1d6 per 10 ft, prone. Feather Fall is offered first.
			if dm:
				engine.fall(_targets(req).map(func(t): return t.id), clampi(int(req.get("feet", 0)), 0, 2000))
		"dm_edit":
			# Fix any number on a creature by hand (see _dm_edit): temp HP, max HP, slots, resources, hit dice,
			# death saves; end its concentration or take an effect off it.
			if dm and not c.is_empty():
				if not _dm_edit(c, req):
					return
		"dm_inspiration":
			# Grant ({"on": true}) or take away Inspiration (PHB p.125) for the chosen characters.
			if dm:
				var on: bool = bool(req.get("on", true))
				var names: PackedStringArray = []
				for t in _targets(req):
					if t.kind == "pc" and bool(t.get("inspiration", false)) != on:
						t.inspiration = on
						if not on:
							t.toggles.erase("use_insp")
						names.append(str(t.name))
				if names.is_empty():
					return
				engine.log_line("[color=#ffd166]✨ %s %s Inspiration.[/color]" % [", ".join(names), "gains" if on else "loses"])
		"set_alignment":
			# A player picks the alignment of a character from before the alignment picker ("" = "Not now":
			# just stop asking). The pick goes on the sheet and back into the owner's character file.
			var code := str(req.get("code", ""))
			if c.is_empty() or c.kind != "pc" or not can_control(peer, c) or not (code == "" or code in Rules.ALIGNMENTS):
				return
			c.align_asked = true
			if code != "":
				c.alignment = code
				var ash: Dictionary = _sheet_of(c)
				if not ash.is_empty():
					ash.alignment = code
					_store_for_owner(c, ash, "", {})
					_broadcast_sheets()
				engine.log_line("%s is %s." % [str(c.name), Rules.alignment_name(code).to_lower()])
		"give_inspiration":
			# A player hands their Inspiration to another player character who has none (PHB p.125).
			var to: Dictionary = engine.C(str(req.get("to", "")))
			if not can_control(peer, c) or not c.get("inspiration", false) or to.is_empty() or to.kind != "pc" or to.id == c.id or to.get("inspiration", false):
				return
			c.inspiration = false
			c.toggles.erase("use_insp")
			to.inspiration = true
			engine.log_line("[color=#ffd166]✨ %s gives their Inspiration to %s.[/color]" % [c.name, to.name])
		"cover":
			# Cover by hand (PHB p.196): {"value": 2} half, 5 three-quarters, 0 none. The DM sets it on any creature,
			# a player on their own. It lasts until the creature moves.
			var cv: int = int(req.get("value", 0))
			if not cv in [0, 2, 5]:
				return
			var covered: PackedStringArray = []
			for t in _targets(req):
				if (dm or can_control(peer, t)) and engine.manual_cover(t) != cv:
					if cv == 0:
						t.erase("cover")
					else:
						t.cover = cv
					covered.append(str(t.name))
			if covered.is_empty():
				return
			engine.log_line("[color=#a59cb5]%s: %s%s.[/color]" % [", ".join(covered), EngineBase.COVER_NAMES[cv], (" (+%d AC and DEX saves until moving)" % cv) if cv > 0 else ""])
		"dm_prepare":
			# Let these characters change their prepared spells again (normally once per long rest).
			if dm:
				var names: PackedStringArray = []
				for t in _pc_targets(req):
					if sheets.has(t.id) and engine.prepares_spells(t):
						t.prep_open = true
						t.erase("prep_swap")
						names.append(str(t.name))
				if names.is_empty():
					status.emit("None of them prepares spells.")
					return
				engine.log_line("[color=#c8a0ff]📖 The DM lets %s prepare spells again.[/color]" % ", ".join(names))
		"dm_lair":
			# A monster with lair actions is in its lair (it takes them on initiative count 20) or not.
			if dm:
				for t in _targets(req):
					if t.get("lair_acts", null) is Array and not t.lair_acts.is_empty():
						t.in_lair = bool(req.get("on", true))
						engine.log_line("[color=#a59cb5]DM: %s is %s its lair.[/color]" % [t.name, "in" if t.in_lair else "not in"])
		"dm_condition":
			if dm:
				var cond: String = req.cond
				var targets := _targets(req)
				# With several creatures selected, apply to all unless every one already has it.
				var all_have := not targets.is_empty() and targets.all(func(t): return engine.has_cond(t, cond))
				for t in targets:
					if all_have:
						engine.remove_effects_where(t, func(e): return e.get("cond", "") == cond)
						engine.log_line("DM removes %s from %s." % [cond, t.name])
					elif not engine.has_cond(t, cond):
						var rounds: int = int(req.get("rounds", 0))
						# A timed condition ends at the end of the creature's Nth turn from now.
						var added: Dictionary = engine.add_effect(t, {"name": cond.capitalize(), "cond": cond, "src": "dm", "rounds": rounds if rounds > 0 else 9999,
							"tick_cid": t.id if rounds > 0 else "none", "tick_on": "end"})
						if not added.is_empty():
							engine.log_line("DM: %s is %s%s." % [t.name, cond, (" for %d round%s" % [rounds, "" if rounds == 1 else "s"]) if rounds > 0 else ""])
		"dm_exhaustion":
			if dm:
				for t in _targets(req):
					_change_exhaustion(t, int(req.get("delta", 1)))
		"dm_team":
			if dm:
				for t in _targets(req):
					t.team = "party" if t.team != "party" else "enemy"
		"dm_owner":
			if dm and not c.is_empty():
				c.owner = int(req.owner)
				c.erase("orphan")
				# Handed to a player: the campaign roster remembers them as the one who plays it.
				if c.kind == "pc" and int(req.owner) != 1 and players.has(int(req.owner)):
					c.player = str(players[int(req.owner)].name)
		"dm_mount_mode":
			# The DM lets a rider's mount act for itself ("independent"), or puts it back under the rider's
			# control ("controlled"), whatever the mount's wits. {"cid": the rider}
			if dm and not c.is_empty():
				var why: String = engine.set_mount_mode(c, str(req.get("mode", "controlled")), true)
				if why != "":
					status.emit(why)
					return
		"dm_init":
			if dm and state.in_combat and not c.is_empty():
				_set_initiative(c, int(req.init))
		"dm_rename":
			if dm and not c.is_empty() and str(req.get("name", "")).strip_edges() != "":
				var nn: String = str(req.name).strip_edges().left(32)
				engine.log_line("DM renames %s to %s." % [c.name, nn])
				c.name = nn
		"dm_start_combat":
			if dm:
				if engine.all_combatants().filter(func(o): return engine.alive(o) and o.kind != "summon").is_empty():
					status.emit("Place some creatures first.")
					return
				# {"surprised": [cids]}: the creatures caught unaware (the Start Combat dialog's ticks).
				engine.start_combat(req.get("surprised", []) if req.get("surprised", []) is Array else [])
		"dm_end_combat":
			if dm and state.in_combat: engine.end_combat()
		"dm_next_turn":
			if dm and state.in_combat: engine.end_turn()
		# Rests: {"window": true} stops before the end so casters can restcast; the DM then finishes it
		# (dm_finish_rest) or calls it off (dm_interrupt_rest). Without it the rest is over at once.
		"dm_short_rest", "dm_long_rest":
			if dm:
				var is_long: bool = str(req.type) == "dm_long_rest"
				if not engine.resting().is_empty():
					_tell(peer, "A rest is already under way: finish it first.")
				elif bool(req.get("window", false)):
					if is_long:
						engine.begin_long_rest()
					else:
						engine.begin_short_rest()
					_restcast_note(false)
				elif is_long:
					engine.long_rest()
				else:
					engine.short_rest()
		"dm_finish_rest":
			if dm:
				if state.in_combat:
					_tell(peer, "End the fight first.")
				else:
					engine.finish_rest()
		"dm_interrupt_rest":
			if dm: engine.interrupt_rest()
		"rest_end":
			# Adventure mode has no DM: a player with a resting character ends the rest ({"interrupt": true}
			# calls it off instead). The DM can too, in any game.
			if dm or _rests_here(peer, c):
				if bool(req.get("interrupt", false)):
					engine.interrupt_rest()
				elif state.in_combat:
					_tell(peer, "End the fight first.")
				elif not engine.resting().is_empty():
					var who_end: String = str(c.get("name", "")) if c is Dictionary and not c.is_empty() else "The DM"
					engine.log_line("[color=#8fd0ff]%s calls an end to the rest.[/color]" % who_end)
					engine.finish_rest()
		"dm_auto_monsters":
			if dm: auto_monsters = req.on
		"dm_clear_dead":
			if dm:
				# Slain monsters and summons only: a dead PC stays so it can be raised (Revivify...).
				for o in engine.all_combatants():
					if o.dead and o.kind != "pc":
						_remove_creature(o)
		"dm_resize":
			if dm:
				_resize(int(req.w), int(req.h))
				_settle_creatures()
		"dm_load_map":
			if dm: _load_map(req.map)
		"dm_clear_map":
			if dm:
				state.cells.fill(EngineBase.FLOOR)
				state.ground = PackedByteArray()
				state.props = []
				state.labels = []
				state.drawings = []
				state.objects = []
				state.stream = {}
		"dm_object":
			# Place an object (a chest gets loot for the party's level), or remove the one already on that cell.
			if dm and engine.in_bounds(req.get("at", Vector2i(-1, -1))):
				var at: Vector2i = req.at
				var here: Array = MapObjects.at(state, at)
				if not here.is_empty():
					for o in here:
						MapObjects.remove(engine, o)
						# Taking a chest away doesn't destroy what the party stored in it.
						if not MapObjects.store_empty(o):
							MapObjects.spill_store(engine, o)
					DetailPaint.record_removed(engine, at)   # (armory chat 23: kept with the world on an endless map)
					MapObjects.SIEGE._note_towers(state)
				elif str(req.get("k", "")).begins_with("siege:"):
					# Armory chat 29: a siege engine for the monsters (or the party's, with "ally"), on exactly that square.
					var sm := str(req.k).trim_prefix("siege:")
					if MapObjects.SIEGE.place(engine, sm, at, "party" if req.get("ally", false) else "enemy", "", false).is_empty():
						status.emit("There's no room there for a siege engine.")
						return
				elif MapObjects.KINDS.has(str(req.get("k", ""))):
					var k := str(req.k)
					if int(MapObjects.KINDS[k].get("cell", -1)) == EngineBase.WALL and not engine.creature_at(at).is_empty():
						status.emit("Someone is standing there.")
						return
					var extra := {}
					if MapObjects.KINDS[k].get("container", false):
						var rng := RandomNumberGenerator.new()
						rng.randomize()
						extra.loot = MapObjects.roll_loot(rng, _party_level(), k == "chest")
						if k == "chest" and req.get("locked", false):
							extra.locked = true
							extra.dc = clampi(int(req.get("dc", 15)), 5, 30)
					var under := EngineBase.FLOOR
					if MapObjects.KINDS[k].get("door", false):
						# A door set into a wall gives the wall back if it is taken away again.
						under = EngineBase.WALL if engine.cell(at) == EngineBase.WALL else EngineBase.FLOOR
						if req.get("locked", false):
							extra.locked = true
							extra.dc = clampi(int(req.get("dc", 15)), 5, 30)
						if MapObjects.KINDS[k].get("secret", false):
							extra.spot = clampi(int(req.get("spot", 15)), 1, 30)
					if MapObjects.KINDS[k].get("npc", false):
						# Someone to talk to (or a bounty board): a made-up name, or one from the DM's NPC library (params).
						if not engine.creature_at(at).is_empty() or (engine.blocks_move(at) and k == "npc"):
							status.emit("There's no room there.")
							return
						var npc := Quests.default_npc(k)
						if req.get("params", null) is Dictionary:
							var lp: Dictionary = req.params.duplicate()
							lp.erase("nid")
							Quests.clean_npc_into(npc, lp)
						MapObjects.place(engine, MapObjects.make(k, at, EngineBase.FLOOR, npc))
					elif k == "trap":
						var trp := MapObjects.make_trap(str(req.get("trap", "pit")), at)
						if req.get("params", null) is Dictionary:
							MapObjects.clean_trap_into(trp, req.params)
						MapObjects.place(engine, trp)
					else:
						MapObjects.place(engine, MapObjects.make(k, at, under, extra))
					for po in MapObjects.at(state, at):
						DetailPaint.record_object(engine, po)   # (armory chat 23: kept with the world on an endless map)
		"dm_door":
			# Open, close, lock, unlock a door; reveal a secret door to the players or hide it again.
			if not dm:
				return
			var door := MapObjects.door_at(state, req.get("at", Vector2i(-1, -1)))
			if door.is_empty():
				return
			match str(req.get("op", "")):
				"open", "close":
					var opening := str(req.op) == "open"
					if not opening and MapObjects.close_blocked(engine, door) != "":
						status.emit("Can't close it: %s." % MapObjects.close_blocked(engine, door))
						return
					MapObjects.set_door(engine, door, opening)
					engine.sfx("door")
				"lock":
					door.locked = true
					door.dc = clampi(int(req.get("dc", door.get("dc", 15))), 5, 30)
					if door.get("open", false) and MapObjects.close_blocked(engine, door) == "":
						MapObjects.set_door(engine, door, false)
				"unlock":
					door.locked = false
				"reveal", "hide":
					if not MapObjects.is_secret(door):
						return
					door.found = str(req.op) == "reveal"
					if door.found:
						engine.log_line("[color=#ffd166]🔍 A secret door is found.[/color]")
				"spot":
					door.spot = clampi(int(req.get("value", 15)), 1, 30)
				"dc":
					door.dc = clampi(int(req.get("value", 15)), 5, 30)
				_:
					return
			DetailPaint.record_object(engine, door)   # (armory chat 23)
		"draw":
			# Anyone draws a line on the map (Drawings): pts = [x0, y0, x1, y1, ...] in squares.
			if Drawings.add(state, _drawer(peer), req.get("pts", []), req.get("col", ""), req.get("w", 3)).is_empty():
				return
		"draw_erase":
			# Erase one line: your own, or (the DM) anyone's.
			var dl := Drawings.find(state, int(req.get("id", -1)))
			if dl.is_empty() or not Drawings.can_erase(dl, _drawer(peer), dm):
				return
			Drawings.erase(state, int(dl.id))
		"draw_clear":
			# Clear your own lines; the DM may clear every line (all: true).
			if Drawings.clear(state, "" if dm and req.get("all", false) else _drawer(peer)) == 0:
				return
		"dm_lamp":
			# Change a lamp's light (bright / dim ft), light it or put it out, or mark it part of the background picture.
			if not dm:
				return
			var lamp: Dictionary = {}
			for o in MapObjects.at(state, req.get("at", Vector2i(-1, -1))):
				if MapObjects.is_lamp(o):
					lamp = o
			if lamp.is_empty() or not req.get("params", null) is Dictionary:
				return
			MapObjects.clean_lamp_into(lamp, req.params)
			DetailPaint.record_object(engine, lamp)   # (armory chat 23)
		"dm_trap":
			# Change a trap's settings, show it to the players or hide it, arm or disarm it, or set it off.
			if not dm:
				return
			var trap: Dictionary = {}
			for o in MapObjects.at(state, req.get("at", Vector2i(-1, -1))):
				if MapObjects.is_trap(o):
					trap = o
			if trap.is_empty():
				return
			match str(req.get("op", "")):
				"edit":
					var p: Dictionary = req.get("params", {}) if req.get("params", null) is Dictionary else {}
					if p.has("trap") and str(p.trap) != str(trap.get("trap", "")) and MapObjects.TRAPS.has(str(p.trap)):
						# Another kind of trap: start from its preset, keeping where it is and whether it was found.
						var fresh := MapObjects.make_trap(str(p.trap), trap.pos)
						for key in trap.keys():
							if not key in ["id", "k", "pos", "under", "hp", "max_hp", "found", "armed"]:
								trap.erase(key)
						for key in fresh:
							if not key in ["pos", "found", "armed"]:
								trap[key] = fresh[key]
						trap.erase("name")
					MapObjects.clean_trap_into(trap, p)
				"reveal", "hide":
					trap.found = str(req.op) == "reveal"
				"arm", "disarm":
					trap.armed = str(req.op) == "arm"
					if trap.armed and int(trap.get("cell", -1)) == EngineBase.PIT:
						# A pit made ready again: its lid back over it.
						trap.erase("cell")
						engine.set_cell(trap.pos, int(trap.get("under", EngineBase.FLOOR)))
				"spring":
					var victim: Dictionary = engine.creature_at(trap.pos)
					if victim.is_empty():
						status.emit("Nobody is standing on the trap.")
						return
					MapObjects.spring(engine, trap, victim)
				_:
					return
			DetailPaint.record_object(engine, trap)   # (armory chat 23)
		"dm_stream":
			# Switch an endless map's growing on or off.
			if dm and not state.get("stream", {}).is_empty():
				state.stream.on = bool(req.get("on", true))
				engine.log_line("[color=#a59cb5]%s[/color]" % ("Endless map: new ground appears as the party nears an edge." if state.stream.on else "Endless map paused: the map stays as it is."))
		"dm_label":
			# Rename (or, with empty text, remove) a place name on the map.
			if dm:
				var labels: Array = state.get("labels", [])
				var li := int(req.get("i", -1))
				if li >= 0 and li < labels.size():
					var txt := str(req.get("text", "")).strip_edges().left(60)
					if txt == "":
						labels.remove_at(li)
					else:
						labels[li].text = txt
		"dm_theme":
			if dm: state.theme = req.theme
		"dm_fog":
			if dm: _set_fog(req)
		"dm_light":
			if dm: _set_light(str(req.get("light", "")))
		"dm_fog_reset":
			if dm:
				Fog.reset(state)
				engine.log_line("[color=#a59cb5]The fog of war rolls back in: the party forgets what it has explored.[/color]")
		"dm_fog_reveal":
			if dm:
				Fog.reveal_all(state)
				engine.log_line("[color=#a59cb5]The DM reveals the whole map.[/color]")
		"dm_fog_paint":
			if dm: Fog.paint(state, req.get("cells", []), bool(req.get("reveal", true)))
		"dm_background":
			if dm:
				_set_background(str(req.get("key", "")), req.get("fit", false))
				_settle_creatures()
		"dm_bg_layer":
			# true: the background image is drawn instead of the terrain (which still sets the rules).
			if dm: state.bg_top = bool(req.get("on", false))
		"dm_bg_rect":
			if dm:
				_set_bg_rect(req)
				_settle_creatures()
		"dm_grid_style":
			# The grid lines over the map: shown or hidden, colour and opacity ({} = the default look).
			if dm:
				var gs := BgAlign.clean_style(req.get("style", {}))
				if gs.is_empty():
					state.erase("grid_style")
				else:
					state.grid_style = gs
		"dm_kick":
			# Party tab: Kick (they may come back) or Kick and bar (not until the game closes).
			if not dm or not _kick(int(req.get("pid", 0)), bool(req.get("bar", false))):
				return
			players_changed.emit()
		"dm_unbar":
			if not dm or not _unbar(str(req.get("name", ""))):
				return
			players_changed.emit()
			return
		"dm_allow_extra":
			# "Players may bring more than one character": checked when a player joins (on unless switched off).
			if dm:
				state.allow_extra = bool(req.get("on", false))
				engine.log_line("[color=#a59cb5]Players %s bring more than one character when they join.[/color]" % ("may now" if state.allow_extra else "may no longer"))
		"dm_handout", "dm_journal", "dm_note":
			if dm:
				_table_op(req)
		"npc_talk":
			# Talk with an NPC within reach (see "NPCs and quests").
			if not _npc_talk(peer, c, req):
				return
		"npc_service":
			# A spellcasting service from a townsperson (an elven healer): {cid, npc, service}.
			var so := _req_npc(req)
			if so.is_empty() or c.is_empty() or not can_control(peer, c):
				return
			if peer != 1 and not Quests.in_reach(engine, c, so):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(so))
				return
			var swhy := Quests.do_service(engine, so, c, str(req.get("service", "")))
			if swhy != "":
				_tell(peer, swhy)
				return
		"site_use":
			# Something done at a minor site (Sites): {cid, npc, act}: climb a watchtower, pray at a shrine, study
			# standing stones, answer a bandit toll (from up to 40 ft off).
			var uo := _req_npc(req)
			if uo.is_empty() or c.is_empty() or not can_control(peer, c) or (not Adventure.on(state) and str(uo.get("k", "")) != "planar_gate"):
				return
			if peer != 1 and not Quests.in_reach(engine, c, uo):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(uo))
				return
			# A portal from a planar item (armory chat 13): the whole party steps through.
			if str(uo.get("k", "")) == "planar_gate" and str(req.get("act", "")) == "cross":
				var gwhy := Realms.cross_problem(engine, c, uo)
				if gwhy != "":
					_tell(peer, gwhy)
					return
				_plane_go(c, str(uo.get("to", "")), "the portal", false, uo)
				return
			# A stair between realms (Realms): the whole party goes down, or up.
			if Realms.is_crossing(uo) and str(req.get("act", "")) == "cross":
				var cwhy := Realms.cross_problem(engine, c, uo) if Realms.on(state.stream) else "This world has no realms below."
				if cwhy != "":
					_tell(peer, cwhy)
					return
				_realm_cross(c, uo)
				return
			var uwhy := Sites.use(engine, c, uo, str(req.get("act", "")))
			if uwhy != "":
				_tell(peer, uwhy)
				return
			_fey_spawns()
		"hold_hire":
			# Armory chat 28: a town's leader charters a stronghold for the party: {cid, npc, kind}.
			var ho := _req_npc(req)
			if ho.is_empty() or c.is_empty() or not can_control(peer, c):
				return
			if peer != 1 and not Quests.in_reach(engine, c, ho):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(ho))
				return
			var hwhy: String = MapObjects.HOLD.hire(engine, c, ho, str(req.get("kind", "")))
			if hwhy != "":
				_tell(peer, hwhy)
		"pit_bout":
			# A bout in an orc stronghold's fighting pit (TownRules): {cid, npc, stake (gp)}.
			var po := _req_npc(req)
			if po.is_empty() or c.is_empty() or not can_control(peer, c):
				return
			if peer != 1 and not Quests.in_reach(engine, c, po):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(po))
				return
			var bwhy := TownRules.bout_problem(engine, po, c, int(req.get("stake", 0)))
			if bwhy != "":
				_tell(peer, bwhy)
				return
			_start_bout(c, po, int(req.stake))
		"npc_train":
			# A gnome master tinker teaches a tool (TownRules): {cid, npc, tool}. Ten days pass.
			var tro := _req_npc(req)
			if tro.is_empty() or c.is_empty() or not can_control(peer, c):
				return
			if peer != 1 and not Quests.in_reach(engine, c, tro):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(tro))
				return
			var twhy := TownRules.train_problem(engine, tro, c, str(req.get("tool", "")))
			if twhy != "":
				_tell(peer, twhy)
				return
			_train(c, tro, str(req.tool))
		"quest_accept", "quest_turn_in", "quest_abandon":
			if not _quest_op(peer, c, req):
				return
		"intro_skip":
			# Polish chat 4: the host ends a first adventure's opening early (the hint card's Skip the intro).
			if peer != 1 or not Opening.skip(state.stream):
				return
			engine.log_line(Opening.LOG.done)
		"dm_npc":
			if not dm or not _dm_npc(req):
				return
			DetailPaint.record_object(engine, _req_npc(req))   # (armory chat 23)
		"dm_quest":
			if not dm or not _dm_quest(req):
				return
		"zz_fault":
			# Tests only: change something, then hit a script error, to check the game rolls the request back.
			if not debug_faults:
				return
			state.zz_touched = true
			var broken: Dictionary = {}
			state.zz_after = broken.no_such_field
	_check_victory()
	_broadcast(engine.events)
	_maybe_run_ai()

## Adventure mode: a party creature outside the fight under way (it walks freely and joins when it acts).
func _outside_fight(c: Dictionary) -> bool:
	return not c.is_empty() and state.in_combat and state.get("fight_only", false) and Adventure.on(state) \
		and str(c.get("team", "")) == "party" and not Adventure.in_fight(state, c)

## The creatures a request is about: "cids" (a multi-selection) or the single "cid".
func _targets(req: Dictionary) -> Array:
	var out: Array = []
	var ids: Array = req.get("cids", [])
	if ids.is_empty() and str(req.get("cid", "")) != "":
		ids = [req.cid]
	for id in ids:
		var t: Dictionary = engine.C(str(id))
		if not t.is_empty() and not t in out:
			out.append(t)
	return out

## True if creature c could stand at p: on the map, not in a wall or pit, not on anyone else.
func _fits(c: Dictionary, p: Vector2i, ignore := "", check_reserve := false) -> bool:
	for q in engine.occupied_cells(c, p):
		if not engine.in_bounds(q) or engine.blocks_move(q) or not engine.creature_at(q, ignore).is_empty() or not Quests.npc_at(state, q).is_empty():
			return false
		if check_reserve:
			for h in state.get("reserve", {}).values():
				if q in engine.occupied_cells(h):
					return false
	return true

## Nearest cell to p where c fits (p itself if it already does).
func _fit_near(c: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, state.w - 1), clampi(p.y, 0, state.h - 1))
	if _fits(c, p, c.get("id", "")):
		return p
	for r in range(1, maxi(state.w, state.h)):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := p + Vector2i(dx, dy)
				if engine.in_bounds(q) and _fits(c, q, c.get("id", "")):
					return q
	return p

## After the map changes shape or terrain: anyone left off the map or inside a wall steps to the nearest free cell.
func _settle_creatures() -> void:
	for o in engine.all_combatants():
		if not engine.alive(o) or engine.in_rope(o):
			continue
		var bad := false
		for q in engine.occupied_cells(o):
			if not engine.in_bounds(q) or engine.blocks_move(q):
				bad = true
		if bad:
			o.pos = _fit_near(o, o.pos)
	for h in state.get("reserve", {}).values():
		h.pos = Vector2i(clampi(h.pos.x, 0, state.w - 1), clampi(h.pos.y, 0, state.h - 1))
	var keep: Array = []
	for p in state.spawns:
		if engine.in_bounds(p):
			keep.append(p)
	state.spawns = keep

## Take a creature off the map, keeping the initiative order pointing at the right creature.
func _remove_creature(t: Dictionary) -> void:
	var was_current: bool = state.in_combat and engine.current().get("id", "") == t.id
	if was_current:
		engine.settle_pending_hit()
	state.combatants.erase(t.id)
	var idx: int = state.order.find(t.id)
	if idx < 0:
		return
	state.order.remove_at(idx)
	if not state.in_combat:
		return
	if state.order.is_empty():
		engine.end_combat()
	elif idx < state.turn:
		state.turn -= 1
	elif was_current:
		state.turn -= 1
		engine._advance()

## Hide a creature from the players (it leaves the map and the initiative, so it can't be targeted),
## or reveal a hidden one (it joins the initiative if a fight is on).
func _toggle_hidden(id: String) -> void:
	if not state.has("reserve"):
		state.reserve = {}
	if state.reserve.has(id):
		var h: Dictionary = state.reserve[id]
		state.reserve.erase(id)
		h.pos = _fit_near(h, h.pos)
		state.combatants[id] = h
		engine.log_line("[color=#ffb347]%s appears![/color]" % h.name)
		if state.in_combat and engine.alive(h):
			_join_initiative(h)
		return
	var t: Dictionary = engine.C(id)
	if t.is_empty() or t.kind == "pc":
		return
	_remove_creature(t)
	state.reserve[id] = t
	status.emit("%s is hidden from the players." % t.name)  # DM-only: the log is shared

func _heal_or_revive(t: Dictionary, amt: int) -> void:
	# The DM can bring back a monster slain by mistake.
	if t.dead and t.kind != "pc":
		t.dead = false
		t.hp = 0
		engine.log_line("DM restores %s." % t.name)
		if state.in_combat and not t.id in state.order:
			_join_initiative(t)
	engine.heal_creature(t, amt, {}, "DM")

## Set current HP outright (DM override). Above 0 also brings a creature back from death.
func _set_hp(t: Dictionary, hp: int) -> void:
	hp = clampi(hp, 0, engine.eff_max_hp(t))
	if hp > 0 and (t.dead or t.death.get("dead", false)):
		t.dead = false
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		if state.in_combat and not t.id in state.order:
			_join_initiative(t)
	var before: int = t.hp
	if hp <= 0 and before > 0:
		# Going down follows the normal rules (unconscious and prone, or slain), not just a number change.
		t.temp_hp = 0
		t.ward = 0
		if not t.form.is_empty():
			engine.end_wild_shape(t)
		engine.apply_damage(t, [{"amount": int(t.hp), "type": "untyped"}], {}, {"magic": true})
		return
	if before <= 0 and hp > 0:
		engine.heal_creature(t, hp, {}, "DM")
		# A creature knocked out wakes up (heal_creature only clears that when it gains hit points).
		engine.remove_effects_where(t, func(e): return e.get("until_healed", false))
		return
	t.hp = hp
	engine.log_line("DM sets %s to %d HP." % [t.name, hp])

## dm_edit: the DM corrects a creature by hand. Any of these keys may be in the request:
##   temp_hp: n · max_hp: n (kept through sheet changes as max_hp_adj) · slots: {level: slots left} · pact: left
##   res: {resource id: uses left} · hd: {die: hit dice left} · death: {"s", "f", "stable"} (a dying character)
##   end_conc: true · remove_effect: an effect's eid
## Returns false when nothing changed.
func _dm_edit(c: Dictionary, req: Dictionary) -> bool:
	var notes: PackedStringArray = []
	if req.has("temp_hp") and int(req.temp_hp) != int(c.temp_hp):
		c.temp_hp = clampi(int(req.temp_hp), 0, 999)
		notes.append("temporary HP %d" % c.temp_hp)
	if req.has("max_hp"):
		var want: int = clampi(int(req.max_hp), 1, 9999)
		var diff: int = want - int(c.max_hp)
		if diff != 0:
			c.max_hp_adj = int(c.get("max_hp_adj", 0)) + diff
			c.max_hp = want
			c.hp = mini(int(c.hp), engine.eff_max_hp(c))
			notes.append("hit point maximum %d" % want)
	if req.get("slots", null) is Dictionary:
		for k in req.slots:
			var lv: int = int(k)
			if lv < 1 or lv > c.slots_max.size():
				continue
			var mx: int = int(c.slots_max[lv - 1])
			var left: int = clampi(int(req.slots[k]), 0, mx)
			if mx - left != int(c.slots_used[lv - 1]):
				c.slots_used[lv - 1] = mx - left
				notes.append("level %d slots %d/%d" % [lv, left, mx])
	if req.has("pact") and int(c.pact_max) > 0:
		var pl: int = clampi(int(req.pact), 0, int(c.pact_max))
		if int(c.pact_max) - pl != int(c.pact_used):
			c.pact_used = int(c.pact_max) - pl
			notes.append("pact slots %d/%d" % [pl, int(c.pact_max)])
	if req.get("res", null) is Dictionary:
		for k in req.res:
			var r: Variant = c.resources.get(str(k), null)
			if not r is Dictionary:
				continue
			var cur: int = clampi(int(req.res[k]), 0, int(r.get("max", 0)))
			if cur != int(r.get("cur", 0)):
				r.cur = cur
				notes.append("%s %d/%d" % [str(r.get("name", k)), cur, int(r.get("max", 0))])
	if req.get("hd", null) is Dictionary and c.get("hd_max", null) is Dictionary:
		var used: Dictionary = c.get("hd_used", {}) if c.get("hd_used", null) is Dictionary else {}
		for die in req.hd:
			if not c.hd_max.has(die):
				continue
			var mx2: int = int(c.hd_max[die])
			var left2: int = clampi(int(req.hd[die]), 0, mx2)
			if mx2 - left2 != int(used.get(die, 0)):
				used[die] = mx2 - left2
				notes.append("hit dice %s %d/%d" % [str(die), left2, mx2])
		c.hd_used = used
	if req.get("death", null) is Dictionary and c.kind == "pc" and int(c.hp) <= 0 and not c.death.get("dead", false):
		var ds: Dictionary = req.death
		var s2: int = clampi(int(ds.get("s", c.death.s)), 0, 2)
		var f2: int = clampi(int(ds.get("f", c.death.f)), 0, 2)
		var st: bool = bool(ds.get("stable", c.death.get("stable", false)))
		if s2 != int(c.death.s) or f2 != int(c.death.f) or st != bool(c.death.get("stable", false)):
			c.death.s = s2
			c.death.f = f2
			c.death.stable = st
			notes.append("death saves ✓%d ✗%d%s" % [s2, f2, ", stable" if st else ""])
	if req.get("end_conc", false) and not c.get("conc", {}).is_empty():
		var spn: String = str(c.conc.get("name", c.conc.get("spell", "a spell")))
		engine.end_concentration(c, true)
		notes.append("concentration on %s ended" % spn)
	var eid: String = str(req.get("remove_effect", ""))
	if eid != "":
		for e in c.effects:
			if str(e.get("eid", "")) == eid:
				var en: String = str(e.get("name", "an effect"))
				engine.remove_effect(c, eid)
				notes.append("%s removed" % (en if en != "" else "an effect"))
				break
	if notes.is_empty():
		return false
	engine.log_line("[color=#a59cb5]DM edits %s: %s.[/color]" % [c.name, ", ".join(notes)])
	return true

# ================================================================ undo
# Before each request the server keeps a copy of the state (and the character sheets). When the request has
# gone through (_broadcast), that copy becomes an undo step, named after what was done; the last UNDO_MAX
# are kept. A request that stops for a player's question (Shield? Counterspell?) or an on-hit choice (Divine
# Smite?) stays one step with its answer. The DM undoes the newest step; a player may ask the DM to undo
# their own last move, and the DM decides (undo_ask / undo_answer). The dice and log lines already shown stay
# in each player's log, followed by a line saying what was undone.

const UNDO_MAX := 20
## Requests that change nothing worth undoing (or the undo machinery itself).
const UNDO_SKIP := ["undo", "undo_ask", "undo_answer", "dm_save", "dm_kick", "dm_unbar", "set_auto_fix", "dm_auto_monsters",
	"dm_scene_add", "dm_scene_copy", "dm_scene_blank", "dm_scene_edit", "dm_scene_set", "dm_scene_move", "dm_scene_remove", "dm_scene_show", "dm_scene_import",
	"dm_handout", "dm_journal", "dm_note", "draw", "draw_erase", "draw_clear"]
## Requests that change things outside the state (another scene, the roster, a character file's history):
## going back past them would tear the game apart, so the steps before them are dropped.
const UNDO_BREAK := ["dm_scene_go", "dm_roster", "set_sheet"]
const UNDO_NAMES := {"dm_hp": "hit points", "dm_set_hp": "set hit points", "dm_fall": "a fall", "dm_edit": "an edit",
	"dm_condition": "a condition", "dm_lair": "a lair switch", "dm_exhaustion": "exhaustion", "dm_start_combat": "start of combat", "dm_end_combat": "end of combat",
	"dm_next_turn": "next turn", "dm_place_monster": "a monster placed", "dm_remove": "a creature removed", "dm_cells": "terrain painted",
	"dm_bg_rect": "map picture aligned", "dm_inspiration": "Inspiration", "dm_short_rest": "a short rest", "dm_long_rest": "a long rest",
	"dm_finish_rest": "the end of a rest", "dm_object": "an object", "dm_team": "a side switched", "dm_hidden": "hidden or revealed",
	"roll": "a roll", "dm_call_check": "a check called", "call_roll": "a called check rolled", "dm_call_close": "a called check closed",
	"dm_contest": "a contest", "dm_door": "a door", "dm_trap": "a trap", "dm_lamp": "a light",
	"npc_talk": "a talk", "site_use": "something done at a site", "road_travel": "a trip by road", "npc_service": "a spell bought", "hold_hire": "builders hired", "pit_bout": "a pit bout", "npc_train": "tool training", "dm_npc": "an NPC changed", "dm_quest": "a quest changed", "quest_accept": "a quest taken on", "quest_turn_in": "a quest handed in", "quest_abandon": "a quest given up"}

var _undo: Array = []            # steps, newest last: {"id", "state", "sheets", "label", "peer", "type", "cid"}
var _undo_open: Dictionary = {}  # the step the request now running will become
var _undo_seq := 0
var _ai_hold: Dictionary = {}    # after an undo: {"cid", "round"} of a turn the AI waits on until the DM plays it

func _undo_clear() -> void:
	_undo = []
	_undo_open = {}
	state.erase("undo_ask")
	state.erase("undo")

## The copy of the state a request starts from, for undo. The question-and-replay machinery (_fix_begin) uses the
## very same copy rather than making a second one, so a copy is never changed or handed to the game as it is:
## whoever restores one duplicates it (_undo_last, _roll_back, _fix_ask_player).
var _snap_fresh: Dictionary = {}   # the copy _undo_mark has just made, for _fix_begin to use as well

func _state_copy() -> Dictionary:
	return state.duplicate(true)

## Before a request: keep the state it starts from.
func _undo_mark(peer: int, req: Dictionary) -> void:
	var typ := str(req.get("type", ""))
	if typ in UNDO_SKIP:
		return
	if typ in UNDO_BREAK:
		_undo_clear()
		return
	# An on-hit choice (or anything else) while a hit waits for one finishes the attack: the same step.
	if not state.get("pending_hit", {}).is_empty() and not _undo_open.is_empty():
		return
	# Dragging the map picture into place sends many requests; Done (final) closes the one step they make.
	if typ == "dm_bg_rect" and not _undo.is_empty() and str(_undo[-1].get("merge", "")) == "bg_rect":
		if bool(req.get("final", false)):
			_undo[-1].erase("merge")
		return
	_undo_open = {"state": _state_copy(), "sheets": sheets.duplicate(true), "label": _undo_label(peer, req),
		"peer": peer, "type": typ, "cid": str(req.get("cid", ""))}
	_snap_fresh = _undo_open.state
	if typ == "dm_bg_rect" and not bool(req.get("final", false)):
		_undo_open.merge = "bg_rect"

## A monster's (or an absent player's) turn played by the AI is a step of its own.
func _undo_mark_ai(cur: Dictionary) -> void:
	_undo_open = {"state": _state_copy(), "sheets": sheets.duplicate(true), "label": "%s's turn (AI)" % str(cur.get("name", "?")),
		"peer": 1, "type": "ai", "cid": str(cur.get("id", ""))}
	_snap_fresh = _undo_open.state

## In _broadcast: the request is through (not waiting on a question), so its copy becomes the newest step.
func _undo_push() -> void:
	if _undo_open.is_empty() or not state.get("pending_fix", {}).is_empty() or not state.get("pending_hit", {}).is_empty():
		return
	# Nothing changed (a refused rename, a toggle set to what it was): nothing to undo.
	if _undo_open.state == state and _undo_open.sheets == sheets:
		_undo_open = {}
		return
	_undo_seq += 1
	_undo_open.id = _undo_seq
	_undo.append(_undo_open)
	_undo_open = {}
	while _undo.size() > UNDO_MAX:
		_undo.pop_front()
	# A player's request to undo their move lapses once something else has happened.
	var ask: Dictionary = state.get("undo_ask", {})
	if not ask.is_empty():
		state.erase("undo_ask")
		engine.log_line("[color=#a59cb5]%s's request to undo a move lapsed: the game moved on.[/color]" % str(ask.get("name", "A player")))

## What players see of the undo list (state.undo): the newest step's name, whose it was, and how many there are.
func _undo_publish() -> void:
	if _undo.is_empty():
		state.erase("undo")
		return
	var top: Dictionary = _undo[-1]
	state.undo = {"n": _undo.size(), "id": int(top.id), "label": str(top.label), "peer": int(top.peer), "type": str(top.type), "cid": str(top.cid)}

## A request left nothing to undo (it was refused, or changed nothing): forget its copy.
func _undo_discard() -> void:
	if state.get("pending_fix", {}).is_empty() and state.get("pending_hit", {}).is_empty():
		_undo_open = {}

func _undo_label(peer: int, req: Dictionary) -> String:
	var typ := str(req.get("type", ""))
	var c: Dictionary = engine.C(str(req.get("cid", "")))
	var who: String = str(c.get("name", "someone"))
	match typ:
		"move":
			return "%s moves" % who
		"face":
			return "%s turns to face another way" % who
		"action":
			var a: Dictionary = engine.find_action(c, str(req.get("aid", ""))) if not c.is_empty() else {}
			return "%s: %s" % [who, str(a.get("name", str(req.get("aid", "an action"))))]
		"end_turn":
			return "%s ends the turn" % str(engine.current().get("name", who))
		"ai_turn":
			return "%s's turn (Auto Turn)" % str(engine.current().get("name", who))
		"roll":
			return "a %s roll" % str(req.get("kind", "check"))
		"dm_edit":
			return "DM: %s edited" % who
	var nm2: String = str(UNDO_NAMES.get(typ, typ.trim_prefix("dm_").replace("_", " ")))
	if typ.begins_with("dm_"):
		return "DM: %s" % nm2
	return "%s: %s" % [who, nm2] if not c.is_empty() else nm2

## Go back one step. `by` names who did it in the log.
func _undo_last(by: String) -> bool:
	if _undo.is_empty():
		status.emit("Nothing to undo.")
		return false
	var step: Dictionary = _undo.pop_back()
	var old_sheets: Dictionary = sheets
	var snap: Dictionary = step.state.duplicate(true)   # the kept copy may also be a replay's (_state_copy): never handed out
	# The log is history (chat lines too): it stays as it is.
	var keep_log: Array = state.get("log", []).duplicate()
	# The engine keeps a reference to this very dictionary, so it is refilled rather than replaced.
	state.clear()
	for k in snap:
		state[k] = snap[k]
	state.log = keep_log
	_publish_journal()
	sheets = step.sheets
	state.erase("pending_fix")
	state.erase("undo_ask")
	_undo_open = {}
	engine.fix_wait = {}
	# Players who have left since: their creatures wait with the DM, as when a connection drops.
	for o in engine.all_combatants():
		if int(o.owner) != 1 and not players.has(int(o.owner)):
			o.owner = 1
			o.orphan = true
	# The players' character files follow their sheets back.
	for cid in sheets:
		if not old_sheets.has(cid) or old_sheets[cid] != sheets[cid]:
			var pc: Dictionary = engine.C(str(cid))
			if not pc.is_empty():
				_store_for_owner(pc, sheets[cid], "", {})
	engine.events = []
	engine.log_line("[color=#ffd166]↶ %s undid: %s. Rolls shown for it no longer count.[/color]" % [by, str(step.label)])
	# A monster's turn that comes back waits for the DM (Run AI turn) instead of replaying straight away.
	_ai_hold = {"cid": str(engine.current().get("id", "")), "round": int(state.get("round", 0))} if state.in_combat else {}
	if state.in_combat and _should_auto(engine.current()):
		engine.log_line("[color=#a59cb5]%s's turn waits: press Run AI turn (or play it) when ready.[/color]" % str(engine.current().get("name", "")))
	var events: Array = [{"t": "undo", "id": int(step.id)}]
	events.append_array(engine.events)
	_broadcast(events)
	_broadcast_sheets()
	return true

## undo / undo_ask / undo_answer requests (see _handle_op).
func _undo_op(peer: int, req: Dictionary) -> void:
	match str(req.get("type", "")):
		"undo":
			if peer == 1:
				_undo_last(my_name if my_name != "" else "The DM")
		"undo_ask":
			# A player asks the DM to take back their own last move. Only while it is still the newest step.
			if peer == 1 or _undo.is_empty() or not state.get("undo_ask", {}).is_empty():
				return
			var top: Dictionary = _undo[-1]
			if str(top.type) != "move" or int(top.peer) != peer:
				_tell(peer, "Only your own last move can be undone, and only before anything else happens.")
				return
			var pname: String = str(players.get(peer, {}).get("name", "A player"))
			state.undo_ask = {"id": int(top.id), "peer": peer, "name": pname, "label": str(top.label)}
			engine.events = []
			engine.log_line("[color=#a59cb5]%s asks the DM to undo: %s.[/color]" % [pname, str(top.label)])
			_broadcast(engine.events)
		"undo_answer":
			var ask: Dictionary = state.get("undo_ask", {})
			if peer != 1 or ask.is_empty():
				return
			state.erase("undo_ask")
			if bool(req.get("ok", false)) and not _undo.is_empty() and int(_undo[-1].id) == int(ask.id):
				_undo_last("The DM (asked by %s)" % str(ask.name))
				return
			engine.events = []
			engine.log_line("[color=#a59cb5]The DM keeps %s's move.[/color]" % str(ask.name))
			_broadcast(engine.events)

## Exhaustion levels are stacked effects carrying mods.exhaustion = 1 each.
func _change_exhaustion(t: Dictionary, delta: int) -> void:
	# The engine handles immunity, stacking, halved max HP at level 4 and death at level 6.
	if delta > 0 and engine.exhaustion(t) < 6:
		engine.add_effect(t, {"name": "Exhaustion", "src": "dm", "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
	elif delta < 0 and engine.remove_exhaustion_level(t):
		engine.log_line("DM: %s loses a level of exhaustion (now %d)." % [t.name, engine.exhaustion(t)])

## Move c to initiative `val`, keeping whoever is acting now as the current turn.
func _set_initiative(c: Dictionary, val: int) -> void:
	var cur_id: String = engine.current().get("id", "")
	c.init = val
	var idx: int = state.order.find(c.id)
	if idx < 0:
		return
	state.order.remove_at(idx)
	var at: int = state.order.size()
	for i in state.order.size():
		var o: Dictionary = engine.C(state.order[i])
		if int(o.get("init", 0)) < val:
			at = i
			break
	state.order.insert(at, c.id)
	state.turn = maxi(0, state.order.find(cur_id))
	engine.log_line("DM sets %s's initiative to %d." % [c.name, val])

## Ability check, skill check or saving throw for each creature in `who`.
## req: kind ("check" | "save"), ability, skill (optional), dc (optional), damage (dice, optional),
## dtype, half (save for half). Damage is rolled once and applied to every creature that fails.
## adv (+1 / -1) and mod (a flat bonus) come from the roll box; hidden (DM only): the DM rolls behind the
## screen and players only see that a roll was made; group (DM only, a check with a DC): the group succeeds
## when at least half succeed (PHB p.175). Checks go through CombatEngine.ability_check, saves through
## EngineBase.saving_throw, so every buff and penalty counts.
func _group_roll(who: Array, req: Dictionary) -> void:
	if who.is_empty():
		return
	var kind: String = str(req.get("kind", "check"))
	var skill: String = str(req.get("skill", ""))
	# A check with a tool (thieves' tools, smith's tools, a gaming set...): Crafting.check_bonus.
	var tool: String = str(req.get("tool", "")) if kind == "check" and Crafting.is_tool_id(str(req.get("tool", ""))) else ""
	if tool != "":
		skill = ""
	var ab: String = str(req.get("ability", Crafting.TOOL_ABILITY.get(tool, Data.SKILLS.get(skill, "dex"))))
	var dc: int = int(req.get("dc", 0))
	var adv: int = clampi(int(req.get("adv", 0)), -1, 1)
	var mod: int = clampi(int(req.get("mod", 0)), -20, 20)
	var hidden: bool = bool(req.get("hidden", false))
	var group: bool = bool(req.get("group", false)) and kind == "check" and dc > 0 and who.size() > 1
	var ev0: int = engine.events.size()
	var was_ask: bool = engine.fix_ask
	if hidden:
		engine.fix_ask = false   # a secret roll asks the player nothing (that would give it away)
	var dmg_expr: String = str(req.get("damage", "")).strip_edges()
	var dmg_total := 0
	if dmg_expr != "" and dc > 0:
		dmg_expr = dmg_expr.replace(" ", "").to_lower()
		if not _valid_dice(dmg_expr):
			status.emit("Can't roll damage \"%s\" (try 4d10 or 2d6+3)." % dmg_expr)
			return
		dmg_total = Dice.roll(dmg_expr).total
	var what: String = (skill.replace("_", " ").capitalize() if skill != "" else Data.ABILITY_NAMES.get(ab, ab)) + (" save" if kind == "save" else " check")
	if tool != "":
		what = "%s (%s) check" % [Data.ABILITY_NAMES.get(ab, ab), Crafting.tool_name(tool)]
	var extras: PackedStringArray = []
	if adv != 0:
		extras.append("with advantage" if adv > 0 else "with disadvantage")
	if mod != 0:
		extras.append(Rules.fmt_mod(mod))
	engine.log_line("[color=#ffd166]%s%s%s%s[/color]" % [what, (" (DC %d)" % dc) if dc > 0 else "", (", %s" % ", ".join(extras)) if not extras.is_empty() else "",
		" (group check)" if group else ""])
	var rolled := 0
	var passed := 0
	for t in who:
		if not engine.alive(t):
			continue
		var ok := true
		if kind == "save":
			if dc > 0:
				ok = engine.saving_throw(t, ab, dc, {}, {"adv": adv, "mod": mod})
			else:
				var b: int = int(t.save_bonus.get(ab, engine.ability_mod(t, ab))) + engine._aura_of_protection(t) + mod
				var sdis: bool = adv < 0 or engine.exhaustion(t) >= 3 or (ab == "dex" and engine.has_cond(t, "restrained"))
				var sadv: bool = adv > 0 or (not hidden and engine.spend_inspiration(t, "%s save" % ab.to_upper()))
				var a: int = 1 if sadv and not sdis else (-1 if sdis and not sadv else 0)
				var r = Dice.roll_d20(a, t.tags.has("halfling_lucky"))
				engine.dice_event(t.id, ab.to_upper() + " save", EngineBase.d20_faces(r), b, int(r.roll) + b)
				engine.log_line("  %s %s save: %d%s %s = [b]%d[/b]" % [engine.nm(t), ab.to_upper(), r.roll, " (adv)" if a > 0 else (" (dis)" if a < 0 else ""), Rules.fmt_mod(b), int(r.roll) + b])
		else:
			var res: Dictionary = engine.ability_check(t, {"ability": ab, "skill": skill, "tool": tool, "dc": dc, "adv": adv, "mod": mod,
				"hidden": hidden, "label": what.replace(" check", ""), "note": _tool_note(t, tool)})
			ok = bool(res.ok)
		rolled += 1
		if ok:
			passed += 1
		if dmg_total > 0:
			var amt: int = dmg_total if not ok else (dmg_total / 2 if req.get("half", true) else 0)
			# Evasion: no damage on a successful DEX save for half, half on a failure.
			if kind == "save" and ab == "dex" and req.get("half", true) and t.features.has("evasion") and not engine.is_incapacitated(t):
				amt = 0 if ok else dmg_total / 2
			if amt > 0:
				engine.apply_damage(t, [{"amount": amt, "type": str(req.get("dtype", "untyped"))}], {}, {"magic": true})
	if group and rolled > 0:
		engine.log_line(_group_verdict(passed, rolled))
	if hidden:
		engine.fix_ask = was_ask
		_hide_rolls(ev0, "[color=#a59cb5]🎲 The DM rolls behind the screen.[/color]")

## A group check (PHB p.175): the group succeeds if at least half its members succeed.
func _group_verdict(passed: int, rolled: int) -> String:
	var ok: bool = passed * 2 >= rolled
	return "[color=%s]Group check: %d of %d succeed, so the group %s.[/color]" % ["#7fdc7f" if ok else "#ff7f7f", passed, rolled, "succeeds" if ok else "fails"]

## The log line's note for a check with a tool: proficiency, expertise, or no such tool in the pack (PHB p.154:
## the check is made with the tool; without it the DM decides, so the log says so).
func _tool_note(t: Dictionary, tool: String) -> String:
	if tool == "" or t.get("kind", "") != "pc":
		return ""
	var note := ""
	if tool in t.get("tool_exp", []):
		note = " (expertise)"
	elif tool in t.get("tools", []):
		note = " (proficient)"
	if t.get("inventory", null) is Array and not Crafting.VEHICLES.has(tool) and not Inventory.has_item(t, tool):
		note += " [color=#e8b84a](no %s in the pack)[/color]" % Crafting.tool_name(tool).to_lower()
	return note

## A roll the DM made in secret: everything it put in the log and the dice tray since event `ev0` goes to the
## DM alone (the chat panel), and players see `public` instead.
func _hide_rolls(ev0: int, public: String) -> void:
	var kept: Array = []
	var gone := 0
	for i in engine.events.size():
		var e: Dictionary = engine.events[i]
		if i >= ev0 and str(e.get("t", "")) in ["log", "dice", "float"]:
			if e.t == "log":
				_dm_notes.append(str(e.text).strip_edges())
				gone += 1
			continue
		kept.append(e)
	engine.events = kept
	state.log = state.log.slice(0, maxi(0, state.log.size() - gone))
	engine.log_line(public)

# ================================================================ called checks
# The DM calls for a check (Session request dm_call_check): picks the check, an optional DC and the creatures.
# Each creature's player gets a prompt and rolls their own (call_roll), with everything their character brings
# (CombatEngine.ability_check). The DC stays on the host (_call_dc): the shared state carries only who has rolled
# and their totals, so players see totals and never the DC or the verdict (user's poll, 2026-11-29); the DM
# sees each verdict privately and the group verdict once everyone has rolled. Nothing times out: the DM can roll
# for anyone still waiting (cid "*"). state.check_calls: [{id, label, ability, skill, tool, cids, rolled
# {cid: total}, group, adv, mod, has_dc}].

var _call_dc: Dictionary = {}   # called check id -> DC (0 = none). Host only.
var _dm_notes: Array = []       # lines for the DM alone, shown when the request goes through (_broadcast)

## The DC of an open called check (0 if none, or on a player's machine).
func call_dc(id: String) -> int:
	return int(_call_dc.get(id, 0))

## What a check request rolls: {ability, skill, tool, label} from kind/ability/skill/tool, or from a roll-box
## pick ("skill:stealth", "check:str", "tool:thieves_tools"). {} for anything else (a save).
func _check_spec(req: Dictionary) -> Dictionary:
	var pick: String = str(req.get("pick", ""))
	var tool := ""
	var skill := ""
	var ab := ""
	if pick != "":
		var parts: PackedStringArray = pick.split(":")
		if parts.size() != 2:
			return {}
		match parts[0]:
			"skill": skill = parts[1]
			"check": ab = parts[1]
			"tool": tool = parts[1]
			_: return {}
	else:
		if str(req.get("kind", "check")) != "check":
			return {}
		tool = str(req.get("tool", ""))
		skill = str(req.get("skill", ""))
		ab = str(req.get("ability", ""))
	if tool != "":
		if not Crafting.is_tool_id(tool):
			return {}
		skill = ""
		ab = str(Crafting.TOOL_ABILITY.get(tool, "dex"))
	elif skill != "":
		if not Data.SKILLS.has(skill):
			return {}
		if ab == "":
			ab = str(Data.SKILLS[skill])
	if not ab in Data.ABILITIES:
		return {}
	var label: String = Crafting.tool_name(tool) if tool != "" else (skill.replace("_", " ").capitalize() if skill != "" else str(Data.ABILITY_NAMES.get(ab, ab)))
	return {"ability": ab, "skill": skill, "tool": tool, "label": label}

func _find_call(id: String) -> Dictionary:
	for cl in state.get("check_calls", []):
		if str(cl.id) == id:
			return cl
	return {}

## The creatures a called check still waits on (on the map, alive, not yet rolled).
func call_waiting(cl: Dictionary) -> Array:
	return cl.get("cids", []).filter(func(cid): return not cl.get("rolled", {}).has(str(cid)) and engine.alive(engine.C(str(cid))))

## dm_call_check {cids, kind/ability/skill/tool, dc, group, adv, mod, helper}: open a called check.
func _call_check(req: Dictionary) -> bool:
	var who: Array = _targets(req).filter(func(t): return engine.alive(t))
	var spec := _check_spec(req)
	if who.is_empty() or spec.is_empty():
		return false
	var dc: int = clampi(int(req.get("dc", 0)), 0, 40)
	var id: String = engine.new_id("call")
	var cids: Array = []
	var names: PackedStringArray = []
	for t in who:
		cids.append(str(t.id))
		names.append(str(t.name))
	var cl := {"id": id, "label": spec.label, "ability": spec.ability, "skill": spec.skill, "tool": spec.tool, "cids": cids, "rolled": {},
		"group": bool(req.get("group", false)) and cids.size() > 1, "adv": clampi(int(req.get("adv", 0)), -1, 1),
		"mod": clampi(int(req.get("mod", 0)), -20, 20), "has_dc": dc > 0}
	_call_dc[id] = dc
	var calls: Array = state.get("check_calls", [])
	calls.append(cl)
	state.check_calls = calls
	engine.log_line("[color=#ffd166]📣 The DM calls for a %s check%s from %s.[/color]" % [spec.label, " (group check)" if cl.group else "", ", ".join(names)])
	# A helper the DM ticked (PHB p.175): advantage on the helped creature's roll.
	var helper: Dictionary = engine.C(str(req.get("helper", "")))
	if not helper.is_empty() and who.size() == 1 and helper.id != who[0].id and engine.conscious(helper):
		engine.give_help(helper, who[0])
	if dc > 0:
		_dm_notes.append("%s check: DC %d (hidden from the players)." % [spec.label, dc])
	return true

## call_roll {id, cid}: roll a called check for a creature you control; the DM can roll for anyone, or with
## cid "*" for everyone still waiting.
func _call_roll(peer: int, req: Dictionary) -> bool:
	var cl := _find_call(str(req.get("id", "")))
	if cl.is_empty():
		return false
	var cid: String = str(req.get("cid", ""))
	var ids: Array = call_waiting(cl) if cid == "*" and peer == 1 else [cid]
	var dc: int = call_dc(str(cl.id))
	var any := false
	for id in ids:
		var t: Dictionary = engine.C(str(id))
		if t.is_empty() or not str(id) in cl.cids or cl.rolled.has(str(id)) or not can_control(peer, t) or not engine.alive(t):
			continue
		var res: Dictionary = engine.ability_check(t, {"ability": cl.ability, "skill": cl.skill, "tool": cl.tool, "dc": dc,
			"adv": int(cl.adv), "mod": int(cl.mod), "show_dc": false, "label": str(cl.label), "note": _tool_note(t, str(cl.tool))})
		cl.rolled[str(id)] = int(res.total)
		if dc > 0:
			_dm_notes.append("%s's %s: %d against DC %d: %s." % [t.name, cl.label, int(res.total), dc, "success" if res.ok else "FAIL"])
		any = true
	if not any:
		return false
	if call_waiting(cl).is_empty():
		engine.log_line("[color=#a59cb5]Everyone has rolled the %s check.[/color]" % cl.label)
		if dc > 0:
			var passed := 0
			for k in cl.rolled:
				if int(cl.rolled[k]) >= dc:
					passed += 1
			_dm_notes.append(_group_verdict(passed, cl.rolled.size()) if cl.group else "%d of %d succeed against DC %d." % [passed, cl.rolled.size(), dc])
	return true

## dm_call_close {id}: the DM is done with a called check (its prompt goes away for anyone who hadn't rolled).
func _call_close(id: String) -> bool:
	var calls: Array = state.get("check_calls", [])
	for i in calls.size():
		if str(calls[i].id) == id:
			calls.remove_at(i)
			state.check_calls = calls
			return true
	return false

## dm_contest {a, b, a_pick, b_pick, hidden, adv_a, adv_b}: a contest (PHB p.174). Both roll; the higher total
## wins; a tie leaves things as they were. The second creature knows the total to beat, so its bonus dice are
## only spent automatically when they could win it.
func _contest(req: Dictionary) -> bool:
	var a: Dictionary = engine.C(str(req.get("a", "")))
	var b: Dictionary = engine.C(str(req.get("b", "")))
	var oa := _check_spec({"pick": str(req.get("a_pick", ""))})
	var ob := _check_spec({"pick": str(req.get("b_pick", ""))})
	if a.is_empty() or b.is_empty() or a.id == b.id or oa.is_empty() or ob.is_empty() or not engine.alive(a) or not engine.alive(b):
		return false
	var hidden: bool = bool(req.get("hidden", false))
	var ev0: int = engine.events.size()
	var was_ask: bool = engine.fix_ask
	if hidden:
		engine.fix_ask = false
	engine.log_line("[color=#ffd166]Contest: %s (%s) against %s (%s)[/color]" % [a.name, oa.label, b.name, ob.label])
	oa.merge({"against": b, "hidden": hidden, "adv": clampi(int(req.get("adv_a", 0)), -1, 1)}, true)
	var ra: Dictionary = engine.ability_check(a, oa)
	ob.merge({"against": a, "hidden": hidden, "adv": clampi(int(req.get("adv_b", 0)), -1, 1), "vs": int(ra.total)}, true)
	var rb: Dictionary = engine.ability_check(b, ob)
	var ta: int = int(ra.total)
	var tb: int = int(rb.total)
	if ta == tb:
		engine.log_line("[color=#a59cb5]A tie (%d each): the situation stays as it was.[/color]" % ta)
	else:
		var w: Dictionary = a if ta > tb else b
		engine.log_line("[color=#7fdc7f]%s wins the contest (%d to %d).[/color]" % [w.name, maxi(ta, tb), mini(ta, tb)])
	if hidden:
		engine.fix_ask = was_ask
		_hide_rolls(ev0, "[color=#a59cb5]🎲 The DM rolls a contest behind the screen.[/color]")
	return true

func _check_victory() -> void:
	# An orc pit bout settles itself: no victory, no experience (see _bout_check).
	if _bout_check():
		return
	var side = engine.side_defeated()
	var adv := Adventure.on(state)
	# Adventure mode: a foe slain before any fight starts (a sneak attack that kills in one shot) never brings a
	# Victory, so its experience comes here instead, as soon as it falls.
	if side == "" and adv and not state.in_combat and advancement() == "xp" and encounter_xp() > 0:
		_award_encounter_xp()
		return
	if side == "enemy":
		engine.log_line("[color=#7fdc7f][b]Victory! All enemies are defeated.[/b][/color]")
		engine.sfx("victory")
		engine.end_combat()
		# Adventure mode: no DM to hand out experience, so it comes at once.
		if adv and advancement() == "xp" and encounter_xp() > 0:
			_award_encounter_xp()
	elif side == "party" and adv:
		var beasts: bool = not state.order.any(func(id): return str(engine.C(str(id)).get("kind", "")) == "pc")
		engine.end_combat()
		if _party_fallen():
			_game_over()
		elif beasts:
			engine.log_line("[color=#ff9c8f]None of your animals or summons are left in the fight: it's over.[/color]")
		else:
			engine.log_line("[color=#ff9c8f][b]Everyone in the fight has fallen…[/b] but %s still stands. Get to them before they bleed out![/color]" %
				", ".join(engine.all_combatants().filter(func(c): return c.kind == "pc" and c.team == "party" and int(c.hp) > 0 and not c.get("dead", false)).map(func(c): return str(c.name))))
	elif side == "party":
		engine.log_line("[color=#ff5050][b]The party has fallen…[/b][/color]")
		engine.sfx("defeat")
		engine.end_combat()

func _should_auto(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	if c.get("ai", false):
		return true
	if c.kind == "pc" and (c.hp <= 0 or engine.is_incapacitated(c)):
		return true
	if c.kind != "pc" and engine.is_incapacitated(c):
		return true
	return auto_monsters and int(c.owner) == 1 and c.team != "party"

func _maybe_run_ai() -> void:
	if not is_server() or _ai_busy or not state.in_combat or not state.get("pending_fix", {}).is_empty():
		return
	var cur = engine.current()
	if not _should_auto(cur):
		return
	# The DM just undid back into this turn: it waits for them (Run AI turn) instead of replaying at once.
	if str(_ai_hold.get("cid", "")) == str(cur.id) and int(_ai_hold.get("round", -1)) == int(state.get("round", 0)):
		return
	_ai_busy = true
	await get_tree().create_timer(AI_DELAY).timeout
	_ai_busy = false
	if state.in_combat and engine.current().get("id", "") == cur.id:
		_run_ai_now()

func _run_ai_now(use_resources := true, allow_move := true) -> void:
	if not state.get("pending_fix", {}).is_empty():
		return
	var cur = engine.current()
	if cur.is_empty():
		return
	# Called from _handle (Auto Turn), the request has already begun; on its own (a monster's turn) it starts here.
	if not _in_handle:
		if not _fix_replaying:
			_undo_mark_ai(cur)
		_fix_begin(func(): _run_ai_now(use_resources, allow_move))
	_ai_hold = {}
	var memo_was := engine.memo_suspend()
	engine.events = []
	ai.use_resources = use_resources
	ai.allow_move = allow_move
	state.legendary_auto = auto_monsters
	ai.run_turn(cur)
	ai.use_resources = true
	ai.allow_move = true
	_check_victory()
	if state.in_combat and engine.current().get("id", "") == cur.id:
		engine.end_turn()
	_check_victory()
	engine.memo_resume(memo_was)
	_broadcast(engine.events)
	if not _in_handle:
		engine.fix_ask = false
		_undo_discard()
	_maybe_run_ai()

## Set (or clear, with "") the map's background image and push its bytes to every player.
func _set_background(key: String, fit := false) -> void:
	if key != "" and CharacterStore.bg_texture(key) == null:
		status.emit("That image could not be loaded.")
		return
	# A different picture starts stretched over the map again (a re-made copy of the same one keeps its place).
	if key != str(state.get("bg", "")) and (key == "" or CharacterStore.bg_original_of(key) == "" \
			or CharacterStore.bg_original_of(key) != CharacterStore.bg_original_of(str(state.get("bg", "")))):
		state.erase("bg_rect")
	state.bg = key
	if key == "":
		return
	_send_bg(key)
	if fit:
		var sz = CharacterStore.bg_texture(key).get_size()
		_resize(state.w, roundi(state.w * sz.y / sz.x))

func _send_bg(key: String) -> void:
	# Backstage, the image waits: the players get it when the party arrives there (_load_map sends it).
	if key != "" and not _backstage:
		_offer_bg(key)

## dm_bg_rect: where the picture sits, in squares ([] = stretched over the map). With w and h the map is resized in
## the same step ("this image is 30 by 20 squares", "crop map to image"). `final` (the DM pressed Done) also
## re-makes the stored copy at the right resolution for that placement.
func _set_bg_rect(req: Dictionary) -> void:
	if req.has("w") and req.has("h"):
		_resize(int(req.w), int(req.h))
	var r := BgAlign.clean_rect(req.get("rect", []))
	if r.is_empty():
		state.erase("bg_rect")
	else:
		state.bg_rect = r
	if bool(req.get("final", false)) and str(state.get("bg", "")) != "" and not r.is_empty():
		var nk := CharacterStore.rebake(str(state.bg), r)
		if nk != str(state.bg) and CharacterStore.bg_texture(nk) != null:
			state.bg = nk
			_send_bg(nk)

func _resize(w: int, h: int) -> void:
	w = clampi(w, BgAlign.MIN_MAP, BgAlign.MAX_MAP_W)
	h = clampi(h, BgAlign.MIN_MAP, BgAlign.MAX_MAP_H)
	var cells = PackedByteArray()
	cells.resize(w * h)
	cells.fill(EngineBase.FLOOR)
	for y in mini(h, state.h):
		for x in mini(w, state.w):
			cells[y * w + x] = state.cells[y * state.w + x]
	var old_ground: PackedByteArray = state.get("ground", PackedByteArray())
	if old_ground.size() == state.w * state.h:
		var ground := PackedByteArray()
		ground.resize(w * h)
		for y in mini(h, state.h):
			for x in mini(w, state.w):
				ground[y * w + x] = old_ground[y * state.w + x]
		state.ground = ground
	state.props = state.get("props", []).filter(func(p): return int(p.x) + int(p.get("w", 1)) <= w and int(p.y) + int(p.get("h", 1)) <= h)
	state.labels = state.get("labels", []).filter(func(l): return float(l.x) < w and float(l.y) < h)
	state.objects = MapObjects.list(state).filter(func(o): return o.pos.x < w and o.pos.y < h)
	state.w = w
	state.h = h
	state.cells = cells
	Fog.reset(state)  # the remembered cells no longer line up

## Average level of the player characters on the map (1 if there are none).
func _party_level() -> int:
	var tot := 0
	var n := 0
	var eng: CombatEngine = _live.engine if _backstage else engine  # backstage chests are for the real party
	for c in eng.all_combatants():
		if c.kind == "pc":
			tot += int(c.get("level", 1))
			n += 1
	return maxi(1, tot / maxi(1, n))

## DM fog-of-war settings: any of "mode" (off / soft / hard), "shared" (party shares vision) and
## "range" (feet creatures see without darkvision; 0 = unlimited).
func _set_fog(req: Dictionary) -> void:
	var f: Dictionary = Fog.settings(state)
	var old := f.duplicate()
	if str(req.get("mode", "")) in Fog.MODES:
		f.mode = str(req.mode)
	if req.has("shared"):
		f.shared = bool(req.shared)
	if req.has("range"):
		f.range = clampi(int(req.range), 0, 1000)
	state.fog = f
	if not state.has("fog_seen"):
		state.fog_seen = {}
	if f.mode != old.mode:
		var says := {"off": "Fog of war is off: everyone sees the whole map.",
			"soft": "Soft fog of war: you see the lay of the land, but only creatures your side can see.",
			"hard": "Hard fog of war: unexplored ground stays hidden until someone sees it."}
		engine.log_line("[color=#a59cb5]%s[/color]" % says[f.mode])
	if f.shared != old.shared:
		engine.log_line("[color=#a59cb5]%s[/color]" % ("The party shares its vision." if f.shared else "Each player now sees only what their own characters see."))
	if f.range != old.range:
		engine.log_line("[color=#a59cb5]%s[/color]" % ("Sight is unlimited." if f.range == 0 else "Without darkvision, creatures see %d ft." % f.range))

## Ambient light for the map (see Lighting): bright, daylight, dim or dark.
func _set_light(light: String) -> void:
	if not light in Lighting.AMBIENTS or light == Lighting.ambient_name(state):
		return
	state.light = light
	var says := {"bright": "The area is brightly lit.", "daylight": "Direct sunlight floods the area.",
		"dim": "Dim light: everything is lightly obscured (disadvantage on Perception that relies on sight).",
		"dark": "Darkness: creatures without darkvision see only what torches and other lights reveal."}
	engine.log_line("[color=#a59cb5]%s[/color]" % says[state.light])

func map_snapshot() -> Dictionary:
	var mons: Array = []
	for c in engine.all_combatants():
		if c.kind == "monster" and not c.dead:
			mons.append({"mid": c.monster_id, "x": c.pos.x, "y": c.pos.y, "team": c.team, "name": c.name})
	for c in state.get("reserve", {}).values():
		if c.kind == "monster" and not c.dead:
			mons.append({"mid": c.monster_id, "x": c.pos.x, "y": c.pos.y, "team": c.team, "name": c.name, "hidden": true})
	var spawns: Array = []
	for p in state.spawns:
		spawns.append([p.x, p.y])
	var custom := {}
	for m in mons:
		if Data.custom_monsters.has(m.mid):
			custom[m.mid] = Data.custom_monsters[m.mid]
	var snap := {"name": state.name, "w": state.w, "h": state.h, "cells": Array(state.cells), "monsters": mons, "spawns": spawns, "theme": state.get("theme", "stone"), "bg": state.get("bg", ""), "bg_top": bool(state.get("bg_top", false)), "custom_monsters": custom, "fog": Fog.settings(state), "light": Lighting.ambient_name(state)}
	if not BgAlign.clean_rect(state.get("bg_rect", [])).is_empty():
		snap.bg_rect = BgAlign.clean_rect(state.bg_rect)
	if not BgAlign.clean_style(state.get("grid_style", {})).is_empty():
		snap.grid_style = BgAlign.clean_style(state.grid_style)
	var ground: PackedByteArray = state.get("ground", PackedByteArray())
	if ground.size() == state.w * state.h or not state.get("props", []).is_empty() or not state.get("labels", []).is_empty():
		snap.ground = Array(ground) if ground.size() == state.w * state.h else []
		snap.props = state.get("props", []).duplicate(true)
		snap.labels = state.get("labels", []).duplicate(true)
	if not MapObjects.list(state).is_empty():
		snap.objects = MapObjects.to_map(state.objects)
	if not state.get("drawings", []).is_empty():
		snap.drawings = state.drawings.duplicate(true)
	# Armory chat 26: changes that wear off (Passwall, frozen water) go back on time after a reload too.
	if MapObjects.DIG.any_temp(state):
		var tc: Array = []
		for e in state.temp_cells:
			tc.append([e.pos.x, e.pos.y, int(e.was), int(e.until), str(e.why), str(e.get("prop", ""))])
		snap.temp_cells = tc
	if not state.get("stream", {}).is_empty():
		snap.stream = state.stream.duplicate(true)
	return snap

## Map dressing from a saved or generated map, checked: per-cell ground materials, props and labels.
func _load_dressing(m: Dictionary, w: int, h: int) -> void:
	var g = m.get("ground", [])
	state.ground = PackedByteArray(g) if (g is Array or g is PackedByteArray) and g.size() == w * h else PackedByteArray()
	var props: Array = []
	for p in m.get("props", []):
		if p is Dictionary and p.has("k") and p.has("x") and p.has("y"):
			var q := {"k": str(p.k).left(24), "x": clampi(int(p.x), 0, w - 1), "y": clampi(int(p.y), 0, h - 1)}
			if p.has("w"): q.w = clampi(int(p.w), 1, 8)
			if p.has("h"): q.h = clampi(int(p.h), 1, 8)
			if p.get("temp", false): q.temp = true
			props.append(q)
	state.props = props.slice(0, 4000)
	var labels: Array = []
	for l in m.get("labels", []):
		if l is Dictionary and l.has("text"):
			labels.append({"text": str(l.text).left(60), "x": clampf(float(l.get("x", 0)), 0, w), "y": clampf(float(l.get("y", 0)), 0, h),
				"kind": str(l.get("kind", "")).left(16), "style": str(l.get("style", "")).left(8)})
	state.labels = labels.slice(0, 200)
	state.drawings = Drawings.load_from(m.get("drawings", []), w, h)
	state.draw_seq = state.drawings.size()
	var temps: Array = []
	for e in m.get("temp_cells", []):
		if e is Array and e.size() >= 5 and int(e[0]) >= 0 and int(e[1]) >= 0 and int(e[0]) < w and int(e[1]) < h and int(e[2]) in [EngineBase.FLOOR, EngineBase.WALL, EngineBase.DIFFICULT, EngineBase.WATER, EngineBase.PIT]:
			temps.append({"pos": Vector2i(int(e[0]), int(e[1])), "was": int(e[2]), "until": int(e[3]), "why": str(e[4]).left(16), "prop": str(e[5]).left(24) if e.size() > 5 else ""})
	state.temp_cells = temps.slice(0, 400)

## Who owns a line drawn by `peer` (Drawings): "DM" for the DM, otherwise the player's name, which stays the same
## from one session to the next (a peer id doesn't).
func _drawer(peer: int) -> String:
	return "DM" if peer == 1 else str(players.get(peer, {}).get("name", "player %d" % peer))

## Load a map. `live` (from the scene book, see _capture_scene) brings back a scene as the party left it: its
## creatures with their wounds, hidden monsters, objects (opened chests, smashed walls), things on the ground
## and what the party had explored. Without it the map's monsters arrive fresh.
func _load_map(m: Dictionary, live: Dictionary = {}) -> void:
	if state.in_combat:
		engine.end_combat()
	var w = int(m.get("w", 24))
	var h = int(m.get("h", 16))
	state.w = w
	state.h = h
	state.cells = PackedByteArray(m.get("cells", []))
	if state.cells.size() != w * h:
		state.cells.resize(w * h)
	state.theme = m.get("theme", "stone")
	_load_dressing(m, w, h)
	# Interactable objects, and the endless-map record if the map grows as the party explores.
	MapObjects.load_into(engine, m.get("objects", []))
	if live.get("objects", null) is Array:
		state.objects = live.objects.duplicate(true)
	state.stream = MapStream.clean(m.get("stream", {}))
	# A new place: nothing explored yet. A map saved with fog settings brings them along.
	Fog.reset(state)
	if m.get("fog", {}) is Dictionary and not m.get("fog", {}).is_empty():
		var mf: Dictionary = m.fog
		state.fog = {"mode": str(mf.get("mode", "off")) if str(mf.get("mode", "off")) in Fog.MODES else "off",
			"shared": bool(mf.get("shared", true)), "range": clampi(int(mf.get("range", 0)), 0, 1000)}
	state.light = str(m.get("light", "bright")) if str(m.get("light", "bright")) in Lighting.AMBIENTS else "bright"
	if live.get("seen", null) is Dictionary:
		state.fog_seen = live.seen.duplicate(true)
	for mid in m.get("custom_monsters", {}):
		if not Data.monsters.has(mid):
			CharacterStore.save_custom_monster(m.custom_monsters[mid])
	state.bg = str(m.get("bg", ""))
	state.bg_top = bool(m.get("bg_top", false))
	# Where the picture sits and how the grid looks (maps saved before these existed: stretched, default grid).
	var br := BgAlign.clean_rect(m.get("bg_rect", []))
	if br.is_empty():
		state.erase("bg_rect")
	else:
		state.bg_rect = br
	var gst := BgAlign.clean_style(m.get("grid_style", {}))
	if gst.is_empty():
		state.erase("grid_style")
	else:
		state.grid_style = gst
	if state.bg != "" and CharacterStore.bg_texture(state.bg) == null:
		state.bg = ""
	_send_bg(state.bg)
	state.name = m.get("name", state.name)
	for c in engine.all_combatants():
		if c.kind != "pc":
			state.combatants.erase(c.id)
	state.reserve = {}
	state.zones = []
	state.items = []
	if not live.is_empty():
		state.reserve = live.get("reserve", {}).duplicate(true)
		state.items = live.get("items", []).duplicate(true)
	# Open Rope Tricks belong to the old map: whoever was inside is back on the ground.
	for c in engine.all_combatants():
		engine.remove_effects_where(c, func(e): return e.get("tag", "") == "rope_trick")
	state.ropes = []
	# A game saved where it stood (not a scene the party walked out of) resumes with its spell zones and ropes.
	if live.get("zones", null) is Array:
		state.zones = live.zones.duplicate(true)
	if live.get("ropes", null) is Array:
		state.ropes = live.ropes.duplicate(true)
	var sp: Array = []
	for p in m.get("spawns", []):
		sp.append(Vector2i(int(p[0]), int(p[1])))
	state.spawns = sp
	var missing: Array = []
	if not live.is_empty():
		_restore_creatures(live.get("creatures", []))
	for mon in ([] if not live.is_empty() else m.get("monsters", [])):
		if Data.monster(str(mon.mid)).is_empty():
			missing.append(str(mon.mid))
			continue
		var cid = add_monster(mon.mid, Vector2i(int(mon.x), int(mon.y)))
		var nc: Dictionary = state.combatants[cid]
		nc.team = mon.get("team", "enemy")
		if str(mon.get("name", "")) != "":
			nc.name = str(mon.name)
		# A band that fights together (an Adventure start's ambushers or goblin camp).
		if str(mon.get("group", "")) != "":
			nc.group = str(mon.group).substr(0, 40)
		if str(mon.get("dgrp", "")) != "":
			nc.dgrp = str(mon.dgrp).left(40)   # (armory chat 23: one of the DM's monster groups)
		if mon.get("hidden", false):
			_toggle_hidden(cid)
	# Player characters go to the start points; anyone left over (or standing in a wall) finds a free cell.
	var i = 0
	for c in engine.all_combatants():
		if c.kind == "pc" and i < sp.size() and _fits(c, sp[i], c.id):
			c.pos = sp[i]
			i += 1
	_settle_creatures()
	for c in engine.all_combatants():
		if c.kind != "monster" and not _fits(c, c.pos, c.id):
			c.pos = _fit_near(c, c.pos)
	engine.log_line("Map \"%s\" loaded." % state.name)
	if Adventure.on(state) and is_server():
		_adventure_begin(live.is_empty())
	if not missing.is_empty():
		engine.log_line("[color=#ff9c8f]Unknown monsters skipped: %s[/color]" % ", ".join(missing))

# ================================================================ scenes
# The DM's scene book: several maps prepared for one game (a town, the road, the dungeon). One scene is live
# in `state`; the rest wait here, on the server only. Moving the party to another scene keeps the one they
# left exactly as it was (see _capture_scene), so coming back finds the same wounded goblins, opened chests
# and explored corridors. Players learn only the names of the scenes the DM shows them (state.scene_list)
# and can look at those places, fog of war applied and never with monsters (scene_view).

## A blank scene's terrain and the default for scenes added from maps saved without fog settings.
func _blank_map(w: int, h: int) -> Dictionary:
	var cells: Array = []
	cells.resize(w * h)
	cells.fill(EngineBase.FLOOR)
	var sp: Array = []
	for i in 6:
		sp.append([2 + (i % 2), clampi(h / 2 - 3 + i, 0, h - 1)])
	return {"name": "New scene", "w": w, "h": h, "cells": cells, "monsters": [], "spawns": sp, "theme": state.get("theme", "stone"),
		"fog": Fog.preset(Fog.DEFAULT_PRESET), "light": "bright"}

func _new_scene_id() -> String:
	_scene_seq += 1
	while scenes.has("s%d" % _scene_seq):
		_scene_seq += 1
	return "s%d" % _scene_seq

## The live map becomes the book's first scene the first time the DM adds one (the party is there, so the
## players see it).
func _ensure_active_scene() -> void:
	if active_scene != "" and scenes.has(active_scene):
		return
	var id := _new_scene_id()
	scenes[id] = {"id": id, "name": str(state.name), "shown": true, "map": {}, "live": {}}
	scene_order.push_front(id)
	active_scene = id
	# Characters that went away before the game had a scene book left from this very map.
	for e in roster.values():
		if str(e.get("scene", "")) == "":
			e.scene = id

## Add a map (MapGenerator output, a saved map, a snapshot) to the book, hidden from players. A map without
## fog settings gets the default (heavy) fog, so loading it later never reveals more than the party sees.
func add_scene(m: Dictionary, shown := false) -> String:
	_ensure_active_scene()
	var map := m.duplicate(true)
	map.erase("report")
	if not map.get("fog", null) is Dictionary or map.fog.is_empty():
		map.fog = Fog.preset(Fog.DEFAULT_PRESET)
	if not str(map.get("light", "")) in Lighting.AMBIENTS:
		map.light = "bright"
	var nm := str(map.get("name", "")).strip_edges().left(60)
	map.name = nm if nm != "" else "Scene %d" % (scenes.size() + 1)
	var id := _new_scene_id()
	scenes[id] = {"id": id, "name": map.name, "shown": shown, "map": map, "live": {}}
	scene_order.append(id)
	return id

## Creatures that go with the party when it moves: the PCs, creatures the players control, and summons
## of any of those. Everyone else stays in the scene.
func _travelers() -> Dictionary:
	var out := {}
	for c in engine.all_combatants():
		if c.kind == "pc" or (str(c.get("team", "")) == "party" and int(c.get("owner", 1)) != 1):
			out[c.id] = true
	var grew := true
	while grew:
		grew = false
		for c in engine.all_combatants():
			# Their summons, and whatever they are riding.
			if not out.has(c.id) and (out.has(str(c.get("summoner", ""))) or (c.has("rider") and out.has(str(c.rider)) and not engine.rider_of(c).is_empty())):
				out[c.id] = true
				grew = true
	return out

## Write the live map back into its scene record: the terrain as a map snapshot, plus everything that has
## changed since it was loaded (see _load_map's `live`).
## `leaving`: the party is moving on (go_to_scene). Otherwise the game is being saved where it stands, and the
## scene keeps everything the campaign roster doesn't (see _capture_into).
func _capture_scene(leaving := true) -> void:
	if active_scene == "" or not scenes.has(active_scene):
		return
	_capture_into(scenes[active_scene], leaving)

## Fill a scene record from the live map. When the party leaves, the travellers go with it and nothing of
## theirs stays (their spells on the creatures here, their spell zones). When the game is saved in place, the
## player characters and their companions go to the roster instead (_capture_roster), every other creature
## stays as it is, and the spell zones and open Rope Tricks are kept for the game to resume with.
func _capture_into(sc: Dictionary, leaving: bool) -> void:
	sc.map = map_snapshot()
	sc.name = str(state.name)
	var travel: Dictionary = _travelers() if leaving else _roster_keeps()
	var stay: Array = []
	var stay_ids := {}
	for c in engine.all_combatants():
		if not travel.has(c.id):
			stay_ids[c.id] = true
	for c in engine.all_combatants():
		if travel.has(c.id):
			continue
		var d: Dictionary = c.duplicate(true)
		if leaving:
			# Effects that came from someone leaving with the party (a PC's Hex, a grapple) don't stay behind.
			d.effects = d.get("effects", []).filter(func(e): return str(e.get("src", "")) == "" or stay_ids.has(str(e.src)) or state.get("reserve", {}).has(str(e.src)))
		stay.append(d)
	sc.live = {"creatures": stay, "reserve": state.get("reserve", {}).duplicate(true), "items": state.get("items", []).duplicate(true),
		"objects": state.get("objects", []).duplicate(true), "seen": state.get("fog_seen", {}).duplicate(true)}
	if not leaving:
		sc.live.zones = state.get("zones", []).duplicate(true)
		sc.live.ropes = state.get("ropes", []).duplicate(true)

## Put a scene's creatures back on the map. An id already in use (a scene from an earlier session) gets a new
## one; new ids always come after every id in the book.
func _restore_creatures(list: Array) -> void:
	for c0 in list:
		var c: Dictionary = c0.duplicate(true)
		if state.combatants.has(c.id):
			c.id = engine.new_id(str(c.id).left(1))
		c.turn = {}
		state.combatants[c.id] = c
	_bump_next_id()

## Keep engine ids unique: next_id goes past every numbered id on the map and in the scene book.
func _bump_next_id() -> void:
	var top := int(state.get("next_id", 1)) - 1
	var ids: Array = state.combatants.keys() + state.get("reserve", {}).keys()
	# Monsters an endless map keeps off the map (MapStream._park) come back under their old ids.
	for e in state.get("stream", {}).get("parked", []):
		ids.append(str(e.c.get("id", "")))
	for id in scenes:
		var mst = scenes[id].get("map", {}).get("stream", {})
		if mst is Dictionary:
			for e in mst.get("parked", []):
				if e is Dictionary and e.get("c", null) is Dictionary:
					ids.append(str(e.c.get("id", "")))
		var live: Dictionary = scenes[id].get("live", {})
		for c in live.get("creatures", []):
			ids.append(c.id)
		ids.append_array(live.get("reserve", {}).keys())
	# Characters on the away list come back under their old ids (spells on others still point at them).
	for cid in roster:
		var e: Dictionary = roster[cid]
		ids.append(str(e.get("c", {}).get("id", "")))
		for m in e.get("companions", []):
			ids.append(str(m.get("id", "")))
	for id in ids:
		var digits := str(id).substr(1)
		if digits.is_valid_int():
			top = maxi(top, int(digits))
	state.next_id = top + 1

## Move the party to another scene. The scene they leave is kept as it is; the one they reach comes back as
## they left it (or fresh, the first time). Arriving shows the scene to the players.
func go_to_scene(id: String) -> void:
	if not scenes.has(id) or id == active_scene:
		return
	if state.in_combat:
		engine.end_combat()
	_capture_scene(true)
	var travel := _travelers()
	# Familiars, summons and the players' other creatures are set aside so loading the map doesn't drop them.
	var carried: Array = []
	for cid in travel:
		var c: Dictionary = state.combatants[cid]
		if c.kind != "pc":
			carried.append(c)
			state.combatants.erase(cid)
	var sc: Dictionary = scenes[id]
	active_scene = id
	sc.shown = true
	_load_map(sc.map, sc.live)
	state.name = str(sc.name)
	for c in carried:
		state.combatants[c.id] = c
		# A mount arrives under its rider; a familiar or summon beside whoever called it.
		var lead: Dictionary = engine.rider_of(c) if c.has("rider") else {}
		if lead.is_empty():
			lead = engine.C(str(c.get("summoner", "")))
		c.pos = _fit_near(c, lead.pos if not lead.is_empty() else _spawn_cell())
	engine.settle_mounts()
	for c in engine.all_combatants():
		if travel.has(c.id):
			engine.remove_effects_where(c, func(e): return str(e.get("src", "")) != "" and not travel.has(str(e.src)))
	engine.events.append({"t": "scene", "name": str(state.name)})
	engine.log_line("[color=#ffd166]📍 The party arrives at %s.[/color]" % state.name)

## The DM's list of scenes, in order (the live one reads the state, so it is always current).
func scene_rows() -> Array:
	var out: Array = []
	for id in scene_order:
		var sc: Dictionary = scenes[id]
		var act: bool = id == active_scene
		var m: Dictionary = sc.map
		out.append({"id": id, "name": str(state.name) if act else str(sc.name), "shown": bool(sc.shown), "active": act,
			"w": int(state.w) if act else int(m.get("w", 0)), "h": int(state.h) if act else int(m.get("h", 0)),
			"light": Lighting.ambient_name(state) if act else str(m.get("light", "bright")),
			"fog": Fog.settings(state) if act else Fog.settings({"fog": m.get("fog", {})}),
			"visited": act or (not sc.get("live", {}).is_empty() and not sc.live.get("staged", false)), "editing": id == edit_scene})
	return out

## What players may know about the scene book: the scenes the DM shows them (and the one they're in).
func _publish_scenes() -> void:
	var pub: Array = []
	for r in scene_rows():
		if r.shown or r.active:
			pub.append({"id": r.id, "name": r.name, "active": r.active})
	state.scene_list = pub
	state.scene = active_scene

func _player_may_see(id: String) -> bool:
	return scenes.has(id) and (id == active_scene or bool(scenes[id].shown))

## A picture of a scene to look at. `full` (the DM): terrain, start points and monsters. For players: the
## terrain only, and under hard fog of war only the ground the party has explored there.
func scene_view(id: String, full: bool) -> Dictionary:
	if not scenes.has(id):
		return {}
	var act: bool = id == active_scene
	var sc: Dictionary = scenes[id]
	var m: Dictionary = map_snapshot() if act else sc.map
	if m.is_empty():
		return {}
	var live: Dictionary = {} if act else sc.get("live", {})
	var seen: Dictionary = state.get("fog_seen", {}) if act else live.get("seen", {})
	var fog: Dictionary = Fog.settings(state) if act else Fog.settings({"fog": m.get("fog", {})})
	var w := int(m.w)
	var h := int(m.h)
	var v := {"id": id, "name": str(state.name) if act else str(sc.name), "w": w, "h": h, "cells": Array(m.cells), "theme": str(m.get("theme", "stone")),
		"active": act, "fog": fog.mode, "light": Lighting.ambient_name(state) if act else str(m.get("light", "bright")), "spawns": [], "monsters": []}
	for k in ["ground", "props", "labels"]:
		if m.has(k):
			v[k] = m[k].duplicate(true)
	v.objects = MapObjects.to_map(live.objects) if live.get("objects", null) is Array else m.get("objects", []).duplicate(true)
	if full:
		v.spawns = m.get("spawns", []).duplicate(true)
		if live.is_empty():
			v.monsters = m.get("monsters", []).duplicate(true)
		else:
			for c in live.get("creatures", []):
				if c.kind != "pc" and not c.dead:
					v.monsters.append({"mid": str(c.get("monster_id", "")), "x": c.pos.x, "y": c.pos.y})
			for c in live.get("reserve", {}).values():
				v.monsters.append({"mid": str(c.get("monster_id", "")), "x": c.pos.x, "y": c.pos.y, "hidden": true})
		return v
	# Players never see a hidden trap or secret door in a scene picture either.
	v.objects = v.objects.filter(func(o): return not (o is Dictionary and MapObjects.hidden(o)))
	if fog.mode == "hard":
		var mask := PackedByteArray()
		mask.resize(w * h)
		for k in seen:
			if seen[k] is PackedByteArray and seen[k].size() == w * h:
				mask = Fog._or_into(mask, seen[k])
		v.explored = mask
		var known := func(x: float, y: float) -> bool:
			var xi := clampi(int(x), 0, w - 1)
			var yi := clampi(int(y), 0, h - 1)
			return mask[yi * w + xi] == 1
		for k in ["props", "objects"]:
			if v.has(k):
				v[k] = v[k].filter(func(p): return known.call(float(p.x), float(p.y)))
		if v.has("labels"):
			v.labels = v.labels.filter(func(l): return known.call(float(l.x), float(l.y)))
	return v

## Ask to look at a scene. The answer arrives as scene_view_arrived (players get only scenes they may see).
func request_scene_view(id: String) -> void:
	if is_server():
		var v := scene_view(id, is_dm())
		if not v.is_empty():
			scene_view_arrived.emit(v, false)
	else:
		_rpc_scene_view_req.rpc_id(1, id)

@rpc("any_peer", "reliable")
func _rpc_scene_view_req(id: String) -> void:
	if not is_server() or not _player_may_see(id):
		return
	var v := scene_view(id, false)
	if not v.is_empty():
		_rpc_scene_view.rpc_id(multiplayer.get_remote_sender_id(), v, false)

## A scene to look at; `shown` when the DM put it on everyone's screen.
@rpc("authority", "reliable")
func _rpc_scene_view(view: Dictionary, shown: bool) -> void:
	scene_view_arrived.emit(view, shown)

# ================================================================ the world map (MapStream "the atlas")

## Ask for the world map: what the party has seen of an endless map, including ground the map has since dropped.
## The answer comes back as world_map_arrived (the host answers itself at once).
func request_world_map() -> void:
	if is_server():
		world_map_arrived.emit(world_map_view())
	elif multiplayer.multiplayer_peer:
		_rpc_world_map_req.rpc_id(1)

## Host: the world map's data: {"chunks": {"cx,cy": bytes} (MapStream.atlas_code per cell, 0 = unseen),
## "towns": [{"name", "x", "y"}], "regions": [{"name", "id", "x", "y", "n", "word"}] (named lands seen), "home": [x, y] (where an adventure set out), "theme"}. Every viewer gets the
## party's shared memory; the map on screen now is drawn over it by the window itself, from the viewer's own fog.
func world_map_view() -> Dictionary:
	var out := {"chunks": {}, "towns": [], "theme": str(state.get("theme", "stone"))}
	if not MapStream.enabled(state):
		return out
	MapStream.atlas_record(engine)
	var st: Dictionary = state.stream
	out.chunks = st.get("atlas", {})
	out.towns = MapStream.atlas_towns(st)
	out.lairs = Lairs.atlas_lairs(st)
	out.minor = Sites.atlas_sites(st) + Adventure.atlas_pockets(st) + Realms.atlas_crossings(st)
	# World generation 9: the map shows one realm at a time, the one the party is in.
	out.realm = Realms.name_of(Realms.realm_of(st)) if Realms.realm_of(st) != "" else ""
	out.landmarks = Landmarks.atlas_landmarks(st)
	out.regions = MapStream.atlas_regions(st)
	out.holds = MapObjects.HOLD.atlas(st)   # armory chat 28: the party's strongholds
	out.waiting = MapStream.atlas_waiting(st)   # the party's animals and companions left behind on dropped ground
	# Armory chat 19: the parts of the world the DM (or a bought map) has shown: coarse pictures, and their towns.
	if Adventure.on(state):
		var rv := PlanetView.reveal_view(st)
		if not rv.is_empty():
			out.reveal = rv
			# Two towns can share a name: the same town is the same name close by, not just the same name.
			for t in rv.towns:
				var dup := false
				for o in out.towns:
					if str(o.name) == str(t.name) and Vector2(float(o.x), float(o.y)).distance_to(Vector2(float(t.x), float(t.y))) < 120.0:
						dup = true
						break
				if not dup:
					out.towns.append(t)
	# The danger of every chunk seen (the window's danger tint), shaped by the land from world generation 4.
	if Adventure.on(state):
		var dg := {}
		for k in out.chunks:
			var parts := str(k).split(",")
			if parts.size() == 2:
				dg[k] = Adventure.danger_chunk(st, Vector2i(int(parts[0]), int(parts[1])))
		out.danger = dg
	if st.get("home", null) is Array and st.home.size() >= 2 and Realms.realm_of(st) == "":
		out.home = [int(st.home[0]), int(st.home[1])]
	return out

@rpc("any_peer", "reliable")
func _rpc_world_map_req() -> void:
	if not is_server():
		return
	var raw := var_to_bytes(world_map_view())
	_rpc_world_map.rpc_id(multiplayer.get_remote_sender_id(), raw.compress(FileAccess.COMPRESSION_ZSTD), raw.size())

@rpc("authority", "reliable")
func _rpc_world_map(packed: PackedByteArray, size: int) -> void:
	if size <= 0 or size > 64 * 1024 * 1024:
		return
	var v = bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_ZSTD))
	if v is Dictionary:
		world_map_arrived.emit(v)

## DM scene requests (all "dm_scene_*"). Messages about hidden scenes go to the DM only.
func _scene_op(req: Dictionary) -> void:
	var id := str(req.get("id", ""))
	match str(req.type):
		"dm_scene_add":
			if req.get("map", null) is Dictionary and not req.map.is_empty():
				var nid := add_scene(req.map, bool(req.get("shown", false)))
				status.emit("Scene added: %s (hidden from players until you show it)." % scenes[nid].name)
		"dm_scene_copy":
			var snap := map_snapshot()
			snap.name = "%s (copy)" % state.name
			add_scene(snap)
		"dm_scene_blank":
			var nid := add_scene(_blank_map(clampi(int(req.get("w", state.w)), BgAlign.MIN_MAP, BgAlign.MAX_MAP_W), clampi(int(req.get("h", state.h)), BgAlign.MIN_MAP, BgAlign.MAX_MAP_H)))
			if req.get("edit", false):
				open_backstage(nid)
		"dm_scene_go":
			if scenes.has(id) and id != active_scene:
				close_backstage()
			go_to_scene(id)
		"dm_scene_edit":
			# Work on a scene away from the party ("" goes back to the party's scene).
			if id == "" or id == active_scene:
				close_backstage()
			else:
				open_backstage(id)
		"dm_scene_set":
			if not scenes.has(id):
				return
			var sc: Dictionary = scenes[id]
			var act: bool = id == active_scene
			if id == edit_scene:
				# The backstage copy is the scene: change it there and save it back into the book.
				_backstage_do(func():
					if req.has("name") and str(req.name).strip_edges() != "":
						state.name = str(req.name).strip_edges().left(60)
					if str(req.get("light", "")) in Lighting.AMBIENTS:
						_set_light(str(req.light))
					if Fog.PRESETS.has(str(req.get("fog", ""))):
						_set_fog(Fog.preset(str(req.fog)))
					_commit_backstage())
			if req.has("name") and str(req.name).strip_edges() != "":
				sc.name = str(req.name).strip_edges().left(60)
				if act:
					state.name = sc.name
				elif sc.map is Dictionary and not sc.map.is_empty():
					sc.map.name = sc.name
			if req.has("shown") and not act:
				sc.shown = bool(req.shown)
				if sc.shown:
					engine.log_line("[color=#a59cb5]🗺 The DM shares a new place with the party: %s (Places).[/color]" % sc.name)
			if str(req.get("light", "")) in Lighting.AMBIENTS:
				if act:
					_set_light(str(req.light))
				else:
					sc.map.light = str(req.light)
			if Fog.PRESETS.has(str(req.get("fog", ""))):
				if act:
					_set_fog(Fog.preset(str(req.fog)))
				else:
					sc.map.fog = Fog.preset(str(req.fog))
		"dm_scene_move":
			var i := scene_order.find(id)
			var j := i + int(req.get("dir", 0))
			if i >= 0 and j >= 0 and j < scene_order.size():
				scene_order[i] = scene_order[j]
				scene_order[j] = id
		"dm_scene_remove":
			if scenes.has(id) and id != active_scene:
				if id == edit_scene:
					close_backstage()
				status.emit("Scene removed: %s." % scenes[id].name)
				scenes.erase(id)
				scene_order.erase(id)
				scene_notes.erase(id)   # its DM notes go with it
		"dm_scene_show":
			# Put a scene on every player's screen (fog of war applied, no monsters).
			if scenes.has(id):
				var v := scene_view(id, false)
				engine.log_line("[color=#a59cb5]🗺 The DM shows the party a map: %s.[/color]" % v.name)
				if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
					for pid in players:
						if int(pid) != 1:
							_rpc_scene_view.rpc_id(int(pid), v, true)
		"dm_scene_import":
			# Another game's scenes, as fresh maps.
			var book: Dictionary = CharacterStore.load_campaign(str(req.get("game", "")))
			var n := 0
			for sid in book.get("order", []):
				var sc = book.get("scenes", {}).get(sid, null)
				if sc is Dictionary and sc.get("map", {}) is Dictionary and not sc.map.is_empty():
					add_scene(sc.map)
					n += 1
			status.emit("Imported %d scene%s." % [n, "" if n == 1 else "s"])
	_save_campaign()
	scenes_changed.emit()

## Server: open the scene book saved for a game (by its name) and resume where it was left. Scenes are saved
## from then on (solo games, which never call this, keep their scenes only until they end).
func open_campaign(name: String) -> void:
	campaign_name = name.strip_edges()
	if campaign_name.validate_filename() == "":
		campaign_name = ""
		return
	roster = {}
	_save_dirty = false
	_was_fighting = false
	last_save = {"t": 0, "ok": true, "error": ""}
	var book: Dictionary = CharacterStore.load_campaign(campaign_name)
	if book.is_empty():
		start_rested = false
		return
	var from_backup := CharacterStore.campaign_loaded_from
	# Tonight's starting point is kept beside the save, whatever happens to the save from here on.
	CharacterStore.campaign_session_start(campaign_name)
	scenes = {}
	scene_order = []
	for sid in book.get("order", []):
		var sc = book.get("scenes", {}).get(sid, null)
		if sc is Dictionary and sc.get("map", null) is Dictionary and not sc.map.is_empty():
			_disown(sc.get("live", {}))
			scenes[str(sid)] = sc
			scene_order.append(str(sid))
	_scene_seq = int(book.get("seq", scenes.size()))
	active_scene = str(book.get("active", ""))
	if not scenes.has(active_scene):
		active_scene = ""
		if not scene_order.is_empty():
			active_scene = scene_order[0]
	_load_roster(book.get("roster", {}))
	_bump_next_id()
	if active_scene != "":
		var sc: Dictionary = scenes[active_scene]
		_load_map(sc.map, sc.live)
	# A game saved without a scene book had just the one map: it comes back the same way.
	var implicit: bool = book.get("implicit", false) and scenes.size() == 1
	if implicit:
		scenes = {}
		scene_order = []
		active_scene = ""
		_scene_seq = 0
	_load_game_state(book.get("game", {}))
	_load_table(book.get("table", {}))
	_enter_dm_characters()
	var fight = book.get("game", {}).get("combat", null) if book.get("game", null) is Dictionary else null
	if from_backup != "":
		engine.log_line("[color=#ff9c8f]The save for \"%s\" couldn't be read, so the game resumes from an older copy (%s). Anything after that copy is lost.[/color]" % [campaign_name, from_backup])
	var away := roster_rows().filter(func(r): return r.away).size()
	if not implicit:
		engine.log_line("[color=#a59cb5]Scene book for \"%s\": %d scene%s. The game resumes at %s.[/color]" % [campaign_name, scenes.size(), "" if scenes.size() == 1 else "s", state.name])
	else:
		engine.log_line("[color=#a59cb5]\"%s\" resumes at %s.[/color]" % [campaign_name, state.name])
	if not roster.is_empty():
		engine.log_line("[color=#a59cb5]%d character%s in this game%s. Each comes back as it was left when its player joins%s.[/color]" % [roster.size(), "" if roster.size() == 1 else "s",
			(", %d waiting for a player" % away) if away > 0 else "", "; everyone starts rested" if start_rested else ""])
	# Starting rested means a new day: a fight that was under way is over.
	if not start_rested:
		_resume_fight(fight)
	start_rested = false
	engine.events = []
	_save_dirty = false
	scenes_changed.emit()
	roster_changed.emit()

func _clear_scenes() -> void:
	scenes = {}
	_clear_table()
	scene_order = []
	active_scene = ""
	campaign_name = ""
	_scene_seq = 0
	edit_scene = ""
	_edit = {}
	roster = {}
	_save_dirty = false
	_was_fighting = false

# ================================================================ saving the game
# A hosted game is saved under its name (CharacterStore.save_campaign): the scene book, the campaign roster
# and the table's settings. It is written when the DM leaves or closes the window, on scene changes, when a
# player drops out, after each fight, and every AUTOSAVE_SECONDS while something has changed, so a crash
# costs a minute at most. Hosting the same name again resumes it (open_campaign).

## Party-wide settings and the table's clock, kept in `state` and saved with the game.
const SAVED_STATE := ["advancement", "treasure", "attune_free", "fabricate_free", "allow_extra", "encumbrance", "shop", "clock", "log", "resting", "auto_cover", "loot_spellbooks", "fey_warp", "firearms", "unknown_items",
	"quests", "quest_seq", "quest_npc", "cal", "party_follow", "wards", "random_curses", "devil_hunt", "shop_maps", "paint_share"]

func _game_state() -> Dictionary:
	var out := {"auto_monsters": auto_monsters}
	for k in SAVED_STATE:
		if state.has(k):
			out[k] = state[k].duplicate(true) if state[k] is Dictionary or state[k] is Array else state[k]
	# A fight in progress: the initiative order, whose turn it is, and what each creature has left this turn.
	if state.in_combat and not state.order.is_empty():
		var turns := {}
		for cid in state.order:
			turns[str(cid)] = engine.C(str(cid)).get("turn", {}).duplicate(true)
		out.combat = {"order": state.order.duplicate(), "turn": int(state.turn), "round": int(state.round),
			"serial": int(state.get("turn_serial", 0)), "turns": turns}
		if state.get("pending_hit", null) is Dictionary:
			out.combat.pending_hit = state.pending_hit.duplicate(true)
	return out

## A game saved in the middle of a fight (a crash, most likely) picks the fight up where it stopped: the same
## initiative order, round and turn. Everyone who was in it is put back on the map at once, the players'
## characters too (the DM holds each until its player joins and takes it over). Monsters stop playing
## themselves, so nothing happens to a character before its player is back; the DM switches that on again.
func _resume_fight(cb) -> void:
	if not cb is Dictionary or not cb.get("order", null) is Array or cb.order.is_empty() or not cb.get("turns", null) is Dictionary:
		return
	for id in roster.keys():
		var e: Dictionary = roster[id]
		if _pc_on_map(str(id)).is_empty() and str(e.c.get("id", "")) in cb.order:
			_roster_enter(e, 1)
	var order: Array = cb.order.filter(func(cid): return state.combatants.has(str(cid)))
	if order.is_empty() or not order.any(func(cid): return engine.C(str(cid)).kind == "pc"):
		return
	var cur_id := str(cb.order[clampi(int(cb.get("turn", 0)), 0, cb.order.size() - 1)])
	state.order = order
	state.turn = maxi(0, order.find(cur_id))
	state.round = maxi(1, int(cb.get("round", 1)))
	state.turn_serial = int(cb.get("serial", 0))
	state.in_combat = true
	for cid in order:
		var c: Dictionary = engine.C(str(cid))
		var t = cb.turns.get(str(cid), null)
		c.turn = t.duplicate(true) if t is Dictionary and t.has("action") and t.has("reaction") else engine.new_turn(c)
	var ph = cb.get("pending_hit", null)
	if ph is Dictionary and state.combatants.has(str(ph.get("cid", ""))) and state.combatants.has(str(ph.get("tid", ""))):
		state.pending_hit = ph.duplicate(true)
	_was_fighting = true
	var was_auto := auto_monsters
	auto_monsters = false
	engine.log_line("[color=#ffd166][b]⚔ The fight picks up where it stopped: round %d, %s's turn.[/b][/color]" % [int(state.round), engine.nm(engine.current())])
	engine.log_line("[color=#a59cb5]Everyone who was in it is back on the map. You hold the players' characters until they join%s[/color]" % (
		"; monsters wait too (tick \"Monsters play automatically\" on the Combat tab when the table is ready)." if was_auto else "."))

## Put saved settings back, taking nothing on trust: a damaged or hand-edited file must not break the game.
func _load_game_state(g) -> void:
	if not g is Dictionary:
		return
	if str(g.get("advancement", "")) in ["xp", "milestone"]:
		state.advancement = str(g.advancement)
	if Inventory.TREASURE_MODES.any(func(m): return m[0] == str(g.get("treasure", ""))):
		state.treasure = str(g.treasure)
	if str(g.get("encumbrance", "")) in ["standard", "variant"]:
		state.encumbrance = str(g.encumbrance)
	for k in ["attune_free", "fabricate_free", "allow_extra", "auto_cover", "fey_warp", "firearms", "unknown_items", "random_curses"]:
		if g.has(k):
			state[k] = bool(g[k])
	var sh = g.get("shop", {})
	if sh is Dictionary and sh.get("open", false) and sh.get("stock", null) is Array and Inventory.SHOPS.has(str(sh.get("kind", ""))):
		state.shop = sh.duplicate(true)
	state.clock = maxi(int(state.get("clock", 0)), int(g.get("clock", 0)))
	# Quests (see Quests), and when each NPC has more work.
	if g.get("quests", null) is Array:
		state.quests = Quests.clean_list(g.quests)
	var top_q := int(g.get("quest_seq", 0))
	for q in Quests.list(state):
		if str(q.id).begins_with("q") and str(q.id).substr(1).is_valid_int():
			top_q = maxi(top_q, int(str(q.id).substr(1)))
	state.quest_seq = top_q
	if g.get("quest_npc", null) is Dictionary:
		var qn := {}
		for k in g.quest_npc:
			var v = g.quest_npc[k]
			if v is Dictionary and qn.size() < 2000:
				qn[str(k).substr(0, 80)] = {"n": clampi(int(v.get("n", 0)), 0, 10000), "next": maxi(0, int(v.get("next", 0)))}
		state.quest_npc = qn
	# The calendar: the run's day and time, and its timed challenges (see GameCalendar).
	var cal: Dictionary = GameCalendar.clean(g.get("cal", null))
	if not cal.is_empty():
		state.cal = cal
	if g.get("log", null) is Array:
		var lines: Array = g.log.filter(func(l): return l is String)
		state.log = lines.slice(maxi(0, lines.size() - 300))
	var r = g.get("resting", {})
	if r is Dictionary and str(r.get("kind", "")) in ["short", "long"] and r.get("who", null) is Array:
		state.resting = r.duplicate(true)
	if g.has("auto_monsters"):
		auto_monsters = bool(g.auto_monsters)
	Inventory.firearms_on = bool(state.get("firearms", false))
	Inventory.identify_on = bool(state.get("unknown_items", true))
	Inventory.CS.random_curses_on = bool(state.get("random_curses", false))
	Inventory.maps_on = bool(state.get("shop_maps", true))

## Server: save the game under its name. Returns false if it has no name (a solo game) or the write failed
## (see last_save; the DM is told once, and again when saving works).
func _save_campaign() -> bool:
	if campaign_name == "" or not is_server() or _backstage or role != "dm":
		return false
	var book := _campaign_book()
	var ok := CharacterStore.save_campaign(campaign_name, book)
	var was_ok: bool = last_save.ok
	last_save = {"t": int(book.saved) if ok else int(last_save.t), "ok": ok, "error": CharacterStore.campaign_error}
	if ok:
		_save_dirty = false
		if not was_ok:
			status.emit("Saving works again: the game is saved.")
	elif was_ok:
		status.emit("⚠ The game could NOT be saved: %s. It will keep trying; your last good save is untouched." % CharacterStore.campaign_error)
	campaign_saved.emit(ok)
	return ok

## Whether this is a game on this computer only (no network): a solo battle or a solo adventure.
func is_solo() -> bool:
	return is_server() and multiplayer.multiplayer_peer is OfflineMultiplayerPeer

## Why the game can't be saved into a slot right now ("" when it can).
func slot_save_blocked() -> String:
	if campaign_name == "" or not is_server() or role != "dm":
		return "This game isn't saved under a name."
	if _backstage:
		return "Come back from backstage first."
	if state.get("adv_over", false):
		return "The party has fallen: load a save instead."
	if state.in_combat:
		return "You can't save during a fight. Finish it first (the game keeps its save from before the fight)."
	return ""

## Adventure mode: save the game as it stands into slot n (CharacterStore save slots), and write the game's
## own save too. `label` is an optional note shown on the slot.
func save_slot(n: int, label := "") -> bool:
	var why := slot_save_blocked()
	if why != "":
		status.emit(why)
		return false
	_save_campaign()
	var book := _campaign_book()
	book.slot_label = label.strip_edges().substr(0, 60)
	var ok := CharacterStore.save_slot(campaign_name, n, book)
	status.emit(("💾 Saved in slot %d." % n) if ok else ("⚠ Couldn't save in slot %d: %s." % [n, CharacterStore.slot_error]))
	return ok

## Adventure mode: load slot n. It becomes the game's save (the one it replaces is kept as the newest
## backup) and the game reopens from it, the way a game over reloads (adventure_reload).
func load_slot(n: int) -> bool:
	if campaign_name == "" or not is_server():
		return false
	var book := CharacterStore.load_slot(campaign_name, n)
	if book.is_empty():
		status.emit("Slot %d is empty or can't be read." % n)
		return false
	book.erase("slot_label")
	# The save being replaced can be put back with the host screen's Restore ("undo").
	CharacterStore.keep_undo(campaign_name)
	if not CharacterStore.save_campaign(campaign_name, book):
		status.emit("⚠ Couldn't load slot %d: %s." % [n, CharacterStore.campaign_error])
		return false
	var ok := adventure_reload("⟲ Slot %d of \"%s\" is loaded." % [n, campaign_name])
	return ok

## The whole game as a book to save (see CharacterStore.save_campaign).
func _campaign_book() -> Dictionary:
	var book := {"version": 2, "app": VERSION, "saved": int(Time.get_unix_time_from_system()), "seq": _scene_seq}
	if Adventure.on(state):
		book.adventure = true
	if scenes.is_empty():
		# No scene book: the one map the game has is saved as a scene, and loads back without a book.
		var only := {"id": "s0", "name": str(state.name), "shown": true, "map": {}, "live": {}}
		_capture_into(only, false)
		book.merge({"implicit": true, "scenes": {"s0": only}, "order": ["s0"], "active": "s0"})
	else:
		_capture_scene(false)
		book.merge({"scenes": scenes, "order": scene_order, "active": active_scene})
	_capture_roster()
	book.roster = roster
	book.game = _game_state()
	# Handouts, the journal and the DM's notes on each scene.
	book.table = _table_record()
	# The password stays in the DM's file: it is never part of the state players are sent.
	book.password = game_password
	return book

## Save the game, then write all of it to one file at `path` for another computer (CharacterStore.export_campaign).
func export_campaign(path: String) -> bool:
	if campaign_name == "" or not is_server():
		status.emit("Only a game hosted under a name can be exported.")
		return false
	_save_campaign()
	var ok := CharacterStore.export_campaign(campaign_name, path)
	status.emit(("Exported \"%s\" to %s." % [campaign_name, path]) if ok else ("Couldn't export the game: %s." % CharacterStore.export_error))
	return ok

## The timer's tick (or, with `now`, a fight just ended): save if anything changed since the last save.
func _autosave(now := false) -> void:
	# Adventure mode keeps the save from before a fight (and never saves a game over), so a party wipe
	# can be tried again.
	if Adventure.on(state) and (state.in_combat or state.get("adv_over", false)):
		return
	if not autosave_on and not now:
		return
	if _save_dirty and role == "dm" and is_server() and campaign_name != "" and not _in_handle and not _backstage:
		_save_campaign()

# ================================================================ campaign roster
# The host's own record of every player character that has been in a saved game: its sheet and its combatant
# exactly as it last stood (hit points, temporary hit points, spell slots, class resources, hit dice, death
# saves, conditions, exhaustion, lasting spells), where it stood, who played it, and the creatures that go
# with it (a familiar, a steed, summons). Characters on the map are written to it on every save; the rest are
# "away". When a player joins, their character comes back from the roster as it was left (_join_character),
# with the build from the player's own file (_merge_build). The DM's own characters come back when the game
# is opened. Away characters can still be given XP, levels, downtime and loot (_pc_targets "away"), which
# reach the player's file the next time they join (_deliver_sheet); the DM can also bring one onto the map
# to run it, send one away, or drop one from the game (_roster_op).

func _roster_on() -> bool:
	return campaign_name != "" and is_server()

## The player character on the map with this character id ({} if it is away or unknown).
func _pc_on_map(char_id: String) -> Dictionary:
	if char_id == "":
		return {}
	for c in state.combatants.values():
		if c.kind == "pc" and str(c.get("char_id", "")) == char_id:
			return c
	return {}

## Creatures the roster keeps when the game is saved: combatant id -> the character id it belongs with. Player
## characters belong with themselves; a familiar, steed or summon with its summoner's character; a creature a
## player was handed with that player's character.
func _roster_keeps() -> Dictionary:
	var out := {}
	var by_owner := {}
	for c in engine.all_combatants():
		if c.kind == "pc" and sheets.has(c.id) and str(c.get("char_id", "")) != "":
			out[c.id] = str(c.char_id)
			if int(c.owner) != 1 and not by_owner.has(int(c.owner)):
				by_owner[int(c.owner)] = str(c.char_id)
	var grew := true
	while grew:
		grew = false
		for c in engine.all_combatants():
			if out.has(c.id) or c.kind == "pc":
				continue
			var root := ""
			if out.has(str(c.get("summoner", ""))):
				root = out[str(c.summoner)]
			elif c.has("rider") and out.has(str(c.rider)) and not engine.rider_of(c).is_empty():
				root = out[str(c.rider)]   # the horse it rides goes where the character goes
			elif str(c.get("team", "")) == "party" and by_owner.has(int(c.get("owner", 1))):
				root = by_owner[int(c.owner)]
			if root != "":
				out[c.id] = root
				grew = true
	return out

## Write every player character on the map (and what goes with it) into the roster, as it stands now.
func _capture_roster() -> void:
	if not _roster_on():
		return
	var keeps := _roster_keeps()
	for cid in keeps:
		var c: Dictionary = state.combatants[cid]
		if c.kind != "pc":
			continue
		var e: Dictionary = roster.get(keeps[cid], {})
		e.id = keeps[cid]
		e.sheet = sheets[cid].duplicate(true)
		e.c = c.duplicate(true)
		e.player = str(c.get("player", ""))
		e.scene = active_scene
		e.companions = []
		e.erase("rest_due")
		roster[e.id] = e
	for cid in keeps:
		var m: Dictionary = state.combatants[cid]
		if m.kind != "pc" and roster.has(keeps[cid]):
			roster[keeps[cid]].companions.append(m.duplicate(true))

## Creatures from a save belong to nobody at the table yet: peer ids are new every time a player connects.
func _disown(live) -> void:
	if not live is Dictionary:
		return
	for c in live.get("creatures", []) + live.get("reserve", {}).values():
		if c is Dictionary and int(c.get("owner", 1)) != 1:
			c.owner = 1

## Read the roster from a saved game, dropping anything that isn't a whole character.
func _load_roster(saved) -> void:
	roster = {}
	if not saved is Dictionary:
		return
	for id in saved:
		var e = saved[id]
		if not e is Dictionary or not e.get("sheet", null) is Dictionary or not e.get("c", null) is Dictionary:
			continue
		if _sheet_problem(e.sheet) != "" or str(e.c.get("kind", "")) != "pc" or not e.c.get("effects", null) is Array:
			continue
		e.id = str(id)
		e.sheet.id = str(id)
		e.c.char_id = str(id)
		e.c.owner = 1
		e.c.turn = {}
		e.c.erase("orphan")
		var mates: Array = []
		for m in e.get("companions", []):
			if m is Dictionary and m.has("id") and m.get("effects", null) is Array:
				m.owner = 1
				m.turn = {}
				mates.append(m)
		e.companions = mates
		e.player = str(e.get("player", ""))
		e.scene = str(e.get("scene", ""))
		if start_rested:
			e.rest_due = true
		roster[str(id)] = e

## Server, after the map is loaded: the DM's own characters (nobody will join to bring them in) step back in.
func _enter_dm_characters() -> void:
	for id in roster.keys():
		var e: Dictionary = roster[id]
		if str(e.get("player", "")) == "" and _pc_on_map(str(id)).is_empty():
			_roster_enter(e, 1)

## The away character a joining player's sheet belongs to ({} if there is none). A premade gets a new id each
## time it is picked on the join screen, so the same player with a character of the same name is the same one.
func _roster_match(incoming: Dictionary, player_name: String) -> Dictionary:
	if not _roster_on():
		return {}
	var id := str(incoming.get("id", ""))
	if roster.has(id):
		return roster[id] if _pc_on_map(id).is_empty() else {}
	for e in roster.values():
		if player_name != "" and str(e.get("player", "")) == player_name and _pc_on_map(str(e.id)).is_empty() \
				and str(e.sheet.get("name", "")) == str(incoming.get("name", "")):
			return e
	return {}

## A long rest for creatures that aren't on the map (the host screen's "start everyone rested"): the same
## rules as the DM's long rest, run on them alone, so the monsters on the map get nothing from it.
func _rest_apart(who: Array) -> void:
	var st := EngineBase.new_state(8, 8)
	for c in who:
		st.combatants[str(c.id)] = c
	var eng := CombatEngine.new(st)
	# "Rested" is a fresh start: someone left dying or unconscious last time was seen to first. (By the book a
	# long rest does nothing for a creature at 0 hit points.) The dead stay dead.
	for c in who:
		if int(c.get("hp", 1)) <= 0 and not c.get("dead", false) and not c.get("death", {}).get("dead", false):
			eng.heal_creature(c, 1, {}, "a night's care")
	eng.long_rest()
	for c in who:
		c.turn = {}

## Put an away character back on the map, exactly as it was left, under `owner`'s control. It stands where
## it stood if the party is still in that scene, otherwise with the party. Returns its combatant id.
func _roster_enter(e: Dictionary, owner: int, at = null) -> String:
	var c: Dictionary = e.c.duplicate(true)
	var old_id := str(c.id)
	if state.combatants.has(c.id) or state.get("reserve", {}).has(c.id):
		c.id = engine.new_id("p")
	c.owner = owner
	c.turn = {}
	c.player = str(e.get("player", ""))
	c.erase("orphan")
	if owner == 1 and c.player != "":
		c.orphan = true   # the DM holds it; its player takes it back by joining
	var mates: Array = []
	var new_ids := {old_id: str(c.id)}
	for m0 in e.get("companions", []):
		var m: Dictionary = m0.duplicate(true)
		var was_id := str(m.id)
		if state.combatants.has(m.id) or state.get("reserve", {}).has(m.id):
			m.id = engine.new_id(str(m.id).left(1))
		new_ids[was_id] = str(m.id)
		m.owner = owner
		m.turn = {}
		m.erase("orphan")
		if c.get("orphan", false):
			m.orphan = true
		mates.append(m)
	# Ties between them follow any new ids: who summoned whom, who rides what.
	for x in [c] + mates:
		for k in ["summoner", "mount", "rider"]:
			if x.has(k) and new_ids.has(str(x[k])):
				x[k] = new_ids[str(x[k])]
	if e.get("rest_due", false):
		_rest_apart([c] + mates)
		e.erase("rest_due")
	sheets[c.id] = e.sheet.duplicate(true)
	var here: bool = str(e.get("scene", "")) == active_scene
	var anchor: Vector2i = _spawn_cell()
	if at is Vector2i:
		anchor = at
	elif here and c.get("pos", null) is Vector2i:
		anchor = c.pos
	# A Rope Trick it was hiding in is only still there if the game resumed in the same place.
	if not here or engine.ropes().is_empty():
		engine.remove_effects_where(c, func(x): return x.get("tag", "") == "rope_trick")
	state.combatants[c.id] = c
	c.pos = _fit_near(c, anchor)
	for m in mates:
		state.combatants[m.id] = m
		m.pos = _fit_near(m, m.pos if here and at == null and m.get("pos", null) is Vector2i else c.pos)
	# The stats come from the sheet again (the rules data may have changed since the save); what has happened to
	# the character stays: damage, spent slots and features, conditions, lasting spells.
	_apply_sheet(c, sheets[c.id])
	if state.in_combat and engine.alive(c) and not state.get("fight_only", false):
		_join_initiative(c)
	e.c = c.duplicate(true)
	_save_dirty = true
	roster_changed.emit()
	return str(c.id)

## Take a player character off the map and onto the away list, with the creatures that go with it. Its
## concentration ends (the spell's caster has left); everything else about it is kept.
func _send_away(c: Dictionary) -> void:
	var id := str(c.get("char_id", ""))
	if not _roster_on() or c.kind != "pc" or id == "" or not sheets.has(c.id):
		_remove_creature(c)
		return
	if not c.get("conc", {}).is_empty():
		engine.end_concentration(c, true)
	var keeps := _roster_keeps()
	var e: Dictionary = roster.get(id, {})
	e.id = id
	e.sheet = sheets[c.id].duplicate(true)
	e.player = str(c.get("player", ""))
	e.scene = active_scene
	e.companions = []
	e.erase("rest_due")
	for cid in keeps:
		if keeps[cid] == id and cid != c.id:
			var m: Dictionary = state.combatants[cid]
			_remove_creature(m)
			var md: Dictionary = m.duplicate(true)
			md.owner = 1
			md.turn = {}
			e.companions.append(md)
	_remove_creature(c)
	var snap: Dictionary = c.duplicate(true)
	snap.owner = 1
	snap.turn = {}
	snap.erase("orphan")
	e.c = snap
	roster[id] = e
	engine.log_line("[color=#a59cb5]%s steps away from the party.[/color]" % c.name)
	_save_dirty = true
	roster_changed.emit()

## DM roster requests: {"op": "enter", "id"} brings an away character onto the map under the DM's control
## (its player takes it back by joining); {"op": "away", "cid"} sends a character on the map away;
## {"op": "forget", "id"} drops an away character from the game for good.
func _roster_op(req: Dictionary) -> void:
	if not _roster_on():
		status.emit("A solo game has no roster. Host a game to keep its characters between sessions.")
		return
	var id := str(req.get("id", ""))
	match str(req.get("op", "")):
		"enter":
			if roster.has(id) and _pc_on_map(id).is_empty():
				# If its player is at the table (the DM sent it away by mistake), it goes straight back to them.
				var to := 1
				for pid in players:
					if int(pid) != 1 and str(roster[id].get("player", "")) != "" and str(players[pid].name) == str(roster[id].player):
						to = int(pid)
				var cid := _roster_enter(roster[id], to)
				engine.log_line("[color=#8fd0ff]%s is back with the party%s.[/color]" % [engine.C(cid).name, "" if to != 1 or str(roster[id].get("player", "")) == "" else " (the DM plays them until their player joins)"])
		"away":
			var c: Dictionary = engine.C(str(req.get("cid", "")))
			if not c.is_empty() and c.kind == "pc" and sheets.has(c.id):
				_send_away(c)
		"forget":
			if roster.has(id) and _pc_on_map(id).is_empty():
				status.emit("%s is no longer part of this game." % str(roster[id].sheet.get("name", "That character")))
				roster.erase(id)
				_save_dirty = true
				roster_changed.emit()
	_broadcast_sheets()

## The DM's list of the game's characters: on the map first, then away. Each: {"id", "name", "player",
## "level", "summary", "hp", "max_hp", "xp", "pending", "away", "cid", "companions"}.
func roster_rows() -> Array:
	var out: Array = []
	if not _roster_on():
		return out
	var seen := {}
	for c in state.combatants.values():
		if c.kind == "pc" and sheets.has(c.id) and str(c.get("char_id", "")) != "":
			seen[str(c.char_id)] = true
			out.append(_roster_row(str(c.char_id), sheets[c.id], c, str(c.get("player", "")), false))
	for id in roster:
		if not seen.has(id):
			var e: Dictionary = roster[id]
			var row := _roster_row(str(id), e.sheet, e.c, str(e.get("player", "")), true)
			row.companions = e.get("companions", []).size()
			out.append(row)
	return out

func _roster_row(id: String, sheet: Dictionary, c: Dictionary, player: String, away: bool) -> Dictionary:
	return {"id": id, "name": str(sheet.get("name", c.get("name", "?"))), "player": player, "level": Rules.total_level(sheet),
		"summary": Rules.class_summary(sheet), "hp": int(c.get("hp", 0)), "max_hp": int(c.get("max_hp", 0)), "xp": int(sheet.get("xp", 0)),
		"pending": Progression.pending_levels(sheet, advancement()), "away": away, "cid": str(c.get("id", "")), "companions": 0}

# ================================================================ backstage
# The DM can work on any scene in the book while the party plays elsewhere: paint it, place and hide monsters,
# set chests, fog and light, or load a generated map into it. The scene gets a state and engine of its own on
# the server; the DM's screen shows it (vstate / vengine) while the players' game carries on untouched in
# `state`. Each DM edit runs with the two swapped (_backstage_do), then goes straight back into the scene book
# (_commit_backstage) and only to the DM's screen, never to the players. The live game's log keeps arriving.

## Requests the DM's screen sends that work on the scene being edited. Party matters (sheets, XP, shops,
## settings) and the scene book still go to the live game; BACKSTAGE_REFUSE needs the party's scene.
const BACKSTAGE_EDIT := ["move", "face", "set_ai", "dm_place_monster", "dm_remove", "dm_hidden", "dm_reveal_all", "dm_move_hidden", "dm_cells",
	"dm_spawn", "dm_hp", "dm_set_hp", "dm_condition", "dm_exhaustion", "dm_team", "dm_rename", "dm_clear_dead", "dm_resize", "dm_load_map",
	"dm_clear_map", "dm_object", "dm_stream", "dm_label", "dm_theme", "dm_fog", "dm_light", "dm_fog_reset", "dm_fog_reveal", "dm_fog_paint",
	"dm_background", "dm_bg_layer", "dm_bg_rect", "dm_grid_style", "dm_door", "dm_trap", "dm_lamp", "dm_npc", "draw", "draw_erase", "draw_clear"]
const BACKSTAGE_REFUSE := ["action", "use_object", "end_turn", "ai_turn", "roll", "stash", "dm_start_combat", "dm_end_combat", "dm_next_turn",
	"dm_short_rest", "dm_long_rest", "dm_finish_rest", "dm_interrupt_rest", "rest_task", "rest_end", "rest_order", "adv_rest", "dm_place_character", "dm_owner", "dm_init",
	"dm_fall", "prepare", "dm_prepare", "dm_mount_mode", "dm_call_check", "call_roll", "dm_call_close", "dm_contest"]

func is_backstage() -> bool:
	return not _edit.is_empty()

## Start working on a scene away from the party (any scene but the one they're on).
func open_backstage(id: String) -> void:
	if not is_server() or not scenes.has(id) or id == active_scene:
		return
	var sc: Dictionary = scenes[id]
	var m: Dictionary = sc.map
	if m.is_empty():
		return
	var st: Dictionary = EngineBase.new_state(int(m.get("w", 24)), int(m.get("h", 16)))
	st.next_id = int(state.get("next_id", 1))
	var eng := CombatEngine.new(st)
	_edit = {"state": st, "engine": eng, "ai": CombatAI.new(eng)}
	edit_scene = id
	_backstage_do(func():
		_load_map(sc.map, sc.live)
		state.name = str(sc.name)
		engine.events = []
		engine.log_line("[color=#c9a7ff]✏ Backstage: %s. Players can't see anything you do here; the party's game carries on.[/color]" % state.name),
		[{"t": "backstage", "on": true, "name": str(sc.name)}])
	scenes_changed.emit()

## Back to the party's scene (every backstage edit is already in the scene book).
func close_backstage() -> void:
	if _edit.is_empty():
		return
	var nm := str(_edit.state.name)
	_edit = {}
	edit_scene = ""
	state_changed.emit([{"t": "backstage", "on": false, "name": str(state.name)},
		{"t": "log", "text": "[color=#c9a7ff]✏ Done with %s. Back with the party at %s.[/color]" % [nm, state.name]}])
	scenes_changed.emit()

## A DM request on the scene being edited.
func _handle_backstage(req: Dictionary) -> void:
	_backstage_do(func():
		_in_handle = true
		_handle_op(1, req)
		_in_handle = false)
	scenes_changed.emit()

## Run f with the backstage scene as `state` / `engine`, then show the DM what it did. Anything that
## broadcasts meanwhile is saved into the scene book instead (see _broadcast).
func _backstage_do(f: Callable, first: Array = []) -> void:
	if _edit.is_empty() or _backstage:
		return
	_live = {"state": state, "engine": engine, "ai": ai}
	state = _edit.state
	engine = _edit.engine
	ai = _edit.ai
	_backstage = true
	_edit_events = null
	state.next_id = maxi(int(state.get("next_id", 1)), int(_live.state.get("next_id", 1)))
	f.call()
	var events: Array = engine.events.duplicate() if _edit_events == null else _edit_events
	state = _live.state
	engine = _live.engine
	ai = _live.ai
	_live = {}
	_backstage = false
	_edit_events = null
	# Ids stay unique between the two maps, so the creatures never clash when the party arrives.
	state.next_id = maxi(int(state.get("next_id", 1)), int(_edit.state.get("next_id", 1)))
	state_changed.emit(first + events)

## Save the backstage scene into its record. A scene the party hasn't visited stays "not visited yet"
## (staged): it keeps no explored ground of the party's, only what the DM revealed.
func _commit_backstage() -> void:
	if not _backstage or not scenes.has(edit_scene):
		return
	var sc: Dictionary = scenes[edit_scene]
	var staged: bool = sc.get("live", {}).is_empty() or sc.live.get("staged", false)
	sc.map = map_snapshot()
	sc.name = str(state.name)
	var stay: Array = []
	for c in engine.all_combatants():
		stay.append(c.duplicate(true))
	sc.live = {"creatures": stay, "reserve": state.get("reserve", {}).duplicate(true), "items": state.get("items", []).duplicate(true),
		"objects": state.get("objects", []).duplicate(true), "seen": state.get("fog_seen", {}).duplicate(true)}
	if staged:
		sc.live.staged = true

# ================================================================ character advancement

## The PCs a DM request is about: the selected ones, or every PC on the party's side if none were picked.
## "away" adds characters from the campaign's away list (by character id): absent players' characters can be
## given XP, levels, downtime and loot too. Their sheets are found with _sheet_of.
func _pc_targets(req: Dictionary) -> Array:
	var out: Array = _targets(req).filter(func(t): return t.kind == "pc" and sheets.has(t.id))
	if out.is_empty() and req.get("cids", []).is_empty() and str(req.get("cid", "")) == "":
		for t in engine.all_combatants():
			if t.kind == "pc" and t.team == "party" and sheets.has(t.id):
				out.append(t)
	var away = req.get("away", [])
	if away is Array and _roster_on():
		for id in away:
			if roster.has(str(id)) and _pc_on_map(str(id)).is_empty() and not roster[str(id)].c in out:
				out.append(roster[str(id)].c)
	return out

## The sheet behind a player character: one on the map (sheets) or one waiting on the away list (the roster).
func _sheet_of(c: Dictionary) -> Dictionary:
	if sheets.has(c.get("id", "")) and is_same(state.combatants.get(c.id, null), c):
		return sheets[c.id]
	var e: Dictionary = roster.get(str(c.get("char_id", "")), {})
	if not e.is_empty() and is_same(e.get("c", null), c):
		return e.sheet
	return sheets.get(c.get("id", ""), {})

func _is_away(c: Dictionary) -> bool:
	return not is_same(state.combatants.get(c.get("id", ""), null), c)

func advancement() -> String:
	return str(state.get("advancement", "milestone"))

## Levels this PC may take right now (granted by the DM or earned with XP, not yet taken).
func pending_levels(cid: String) -> int:
	if not sheets.has(cid):
		return 0
	return Progression.pending_levels(sheets[cid], advancement())

func _broadcast_sheets() -> void:
	if not is_server():
		return
	for cid in sheets.keys():
		if not state.combatants.has(cid) and not state.get("reserve", {}).has(cid):
			sheets.erase(cid)
	sheets_changed.emit()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_sheets.rpc(sheets)

## Tell one peer something (the DM sees it in their log; a player in theirs).
func _tell(peer: int, text: String) -> void:
	if peer == 1 or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		status.emit(text)
	else:
		_rpc_status.rpc_id(peer, text)

## Have the character's owner save the new sheet. `label` names the backup of the old version
## (empty for small updates such as XP, which don't make a backup).
func _store_for_owner(c: Dictionary, sheet: Dictionary, label: String, old_sheet: Dictionary) -> void:
	_save_dirty = true
	var owner := int(c.owner)
	if owner == 1 or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		store_local(sheet, label, old_sheet)
	elif owner in multiplayer.get_peers():
		_rpc_store_sheet.rpc_id(owner, sheet, label, old_sheet)

## Save a sheet from the game into this machine's character store, backing up the version it replaces.
## Characters that were never saved here (premades) are only written for real changes, not XP ticks.
## `always` saves even those (a character that has joined a saved campaign must be there to come back with).
func store_local(sheet: Dictionary, label: String, old_sheet: Dictionary = {}, always := false) -> void:
	var id := str(sheet.get("id", ""))
	if id == "":
		return
	var full: Dictionary = CharacterStore.get_character(id)
	if full.is_empty() and label == "" and not always:
		return
	var old: Dictionary = full if not full.is_empty() else old_sheet.duplicate(true)
	var hist: Array = full.get("history", [])
	if label != "" and not old.is_empty():
		old = old.duplicate(true)
		old.history = hist
		Progression.push_history(old, label)
		hist = old.history
	var out: Dictionary = Progression.strip_history(sheet)
	# The portrait key is this machine's; keep the local one if the game's copy lost it.
	if str(out.get("portrait", "")) == "" and not full.is_empty():
		out.portrait = full.get("portrait", "")
	CharacterStore.persist_portrait(str(out.get("portrait", "")))
	out.history = hist
	CharacterStore.save_character(out)

## A character changes its prepared spells ({class id: [leveled spell ids]}, one list per class that prepares):
## once after each long rest (c.prep_open, set as the rest begins so the restcasting pause counts), never in a
## fight. The DM can do it for anyone at any time, or open it again with dm_prepare. Returns true when done.
func _prepare_spells(peer: int, c: Dictionary, lists) -> bool:
	if c.is_empty() or c.kind != "pc" or not can_control(peer, c) or not sheets.has(c.id) or not lists is Dictionary:
		return false
	if state.in_combat:
		_tell(peer, "Spells are prepared outside a fight.")
		return false
	if peer != 1 and not c.get("prep_open", false):
		_tell(peer, "%s has already prepared spells since the last long rest. The next change comes after the next one (or when the DM allows it)." % c.name)
		return false
	var old: Dictionary = sheets[c.id]
	var why: String = Rules.prepare_problem(old, lists)
	if why != "":
		_tell(peer, "Spells not prepared: " + why)
		return false
	var was: Array = []
	for i in Rules.prepare_info(old):
		was.append_array(i.prepared)
	var sheet: Dictionary = Rules.with_prepared(old, lists)
	var now: Array = []
	for i in Rules.prepare_info(sheet):
		now.append_array(i.prepared)
	# Armory chat 17: a TCoE spellbook's study opens one swap only: one spell out, one of its school in.
	var sw = c.get("prep_swap", null)
	if sw is Dictionary and not sw.is_empty() and peer != 1:
		var add_ids: Array = now.filter(func(x): return not x in was)
		var drop_ids: Array = was.filter(func(x): return not x in now)
		if add_ids.size() > 1 or drop_ids.size() > 1 or add_ids.any(func(x): return str(Data.spell(x).get("school", "")) != str(sw.get("school", ""))):
			_tell(peer, "The book's study lets you swap one prepared spell for one %s spell, no more." % str(sw.get("school", "")))
			return false
	var added: Array = now.filter(func(x): return not x in was).map(func(x): return str(Data.spell(x).get("name", x)))
	var dropped: Array = was.filter(func(x): return not x in now).map(func(x): return str(Data.spell(x).get("name", x)))
	sheets[c.id] = sheet
	_apply_sheet(c, sheet)
	c.erase("prep_open")
	c.erase("prep_new")
	c.erase("prep_swap")
	var what: String = "keeps the same spells prepared"
	if not added.is_empty() or not dropped.is_empty():
		what = "prepares new spells" + ((": " + ", ".join(added)) if not added.is_empty() else "") \
			+ ((" (no longer: %s)" % ", ".join(dropped)) if not dropped.is_empty() else "")
	engine.log_line("[color=#c8a0ff]📖 %s %s.[/color]" % [c.name, what])
	_store_for_owner(c, sheet, "", {})
	_broadcast_sheets()
	return true

## A player (or the DM) replaces a PC's sheet: a level-up, a restore from history or a plan edit.
func _set_sheet(peer: int, c: Dictionary, incoming, label: String) -> void:
	if c.is_empty() or c.kind != "pc" or not can_control(peer, c) or not incoming is Dictionary or not sheets.has(c.id):
		return
	var dm := peer == 1
	var old: Dictionary = sheets[c.id]
	var sheet: Dictionary = Progression.strip_history(incoming)
	var base := Rules.new_character()
	for k in base:
		if not sheet.has(k):
			sheet[k] = base[k]
	sheet.erase("history")
	var err := _sheet_problem(sheet)
	if err != "":
		_tell(peer, "Sheet not accepted: " + err)
		return
	var before := Rules.total_level(old)
	var after := Rules.total_level(sheet)
	if not dm:
		if after != before and state.in_combat:
			_tell(peer, "Levels change outside combat. Finish the fight first.")
			return
		if after > Progression.allowed_level(old, advancement()):
			_tell(peer, "%s can't go above level %d yet: %s" % [old.get("name", "That character"), Progression.allowed_level(old, advancement()),
				"not enough XP." if advancement() == "xp" else "the DM hasn't granted that level."])
			return
		# A wizard's spellbook grows by two spells a level; more come only from copying (Inventory) or the DM.
		if Rules.class_level(sheet, "wizard") > 0:
			sheet.book_extra = Rules.spellbook_extra(old)
			var book_why: String = Rules.spellbook_problem(sheet)
			if book_why != "" and Rules.wizard_spellbook(sheet).size() > Rules.wizard_spellbook(old).size():
				_tell(peer, "Sheet not accepted: " + book_why)
				return
	sheet.portrait = str(old.get("portrait", ""))
	_keep_game_fields(sheet, old)
	sheets[c.id] = sheet
	_apply_sheet(c, sheet)
	if after > before:
		engine.log_line("[color=#ffd166][b]⬆ %s reaches level %d![/b] (%s)[/color]" % [c.name, after, Rules.class_summary(sheet)])
	elif after < before:
		engine.log_line("[color=#ffd166]%s's sheet goes back to level %d (%s).[/color]" % [c.name, after, Rules.class_summary(sheet)])
	elif label.begins_with("Before restoring"):
		engine.log_line("[color=#ffd166]%s restores an earlier version of their sheet.[/color]" % c.name)
	_store_for_owner(c, sheet, label, old)
	_broadcast_sheets()

## What the game owns on a sheet, copied from the game's copy `old` onto a new version of it: the player's
## side decides the build, never these.
func _keep_game_fields(sheet: Dictionary, old: Dictionary) -> void:
	# The DM's grants and XP aren't the player's to change.
	sheet.xp = int(old.get("xp", 0))
	sheet.level_cap = int(old.get("level_cap", 0))
	sheet.id = str(old.get("id", sheet.get("id", "")))
	# What a character carries is the game's to change (loot, the shop), not an old copy of the sheet's.
	sheet.inventory = old.get("inventory", []).duplicate(true)
	sheet.coins = old.get("coins", {}).duplicate()
	# So are downtime days (the DM grants them) and crafting projects (worked on with them).
	for k in ["downtime", "dt_half", "crafting", "craft_seq"]:
		if old.has(k):
			sheet[k] = old[k].duplicate(true) if old[k] is Array else old[k]
		else:
			sheet.erase(k)
	Inventory.sync_equipment(sheet)

## A character comes back with the sheet from its player's own machine (see the campaign roster). The player's
## file decides the build: class levels, spells, feats, scores, portrait. The game's copy decides what the game
## owns (_keep_game_fields), and the character keeps its wounds and spent slots (_apply_sheet).
func _merge_build(c: Dictionary, incoming: Dictionary) -> void:
	if c.is_empty() or not sheets.has(c.id):
		return
	var old: Dictionary = sheets[c.id]
	var sheet: Dictionary = Progression.strip_history(incoming)
	var base := Rules.new_character()
	for k in base:
		if not sheet.has(k):
			sheet[k] = base[k]
	sheet.erase("history")
	var err := _sheet_problem(sheet)
	if err != "":
		status.emit("%s's own copy of the sheet wasn't used (%s) The game's copy stands." % [c.name, err])
		return
	_keep_game_fields(sheet, old)
	# A portrait the game holds beats an empty one or the automatic class icon.
	if str(old.get("portrait", "")) != "" and (str(sheet.get("portrait", "")) == "" or (sheet.get("portrait_auto", false) == true and old.get("portrait_auto", false) != true)):
		sheet.portrait = str(old.get("portrait", ""))
		sheet.portrait_template = str(old.get("portrait_template", ""))
		sheet.erase("portrait_auto")
	if sheet == old:
		return
	var before := Rules.total_level(old)
	var after := Rules.total_level(sheet)
	sheets[c.id] = sheet
	_apply_sheet(c, sheet)
	_save_dirty = true
	if after != before:
		engine.log_line("[color=#ffd166]%s arrives at level %d (%s); the game had them at level %d.[/color]" % [c.name, after, Rules.class_summary(sheet), before])
	else:
		status.emit("%s's player changed the sheet since last time (spells, feats, scores or looks)." % c.name)

func _sheet_problem(sheet: Dictionary) -> String:
	var classes = sheet.get("classes", [])
	if not classes is Array or classes.is_empty():
		return "it has no classes."
	var total := 0
	var seen := {}
	for c in classes:
		if not c is Dictionary or Data.cls(str(c.get("id", ""))).is_empty():
			return "unknown class."
		if seen.has(c.id):
			return "a class appears twice."
		seen[c.id] = true
		var lv := int(c.get("level", 0))
		if lv < 1 or lv > 20:
			return "class levels must be 1 to 20."
		total += lv
	if total > 20:
		return "total level can't exceed 20."
	return ""

## Rebuild a PC's combat stats from a new sheet, keeping where it stands and what has happened to it:
## damage taken, spent slots and features, conditions, concentration, initiative.
## Armory chat 3: an alignment a rule changed in play (lycanthropy, EngineBase.shift_alignment) goes onto the
## sheet, with the curse and what to give back. True when something changed.
## The entry `e` ended up in after an identification merged it into a like stack (or `e` itself).
func _found_entry(c: Dictionary, e: Dictionary) -> Dictionary:
	if e in Inventory.list(c):
		return e
	for o in Inventory.list(c):
		if Inventory._same_stack(o, e) or (str(o.get("id", "")) == str(e.get("id", "")) and not Inventory.unknown(o)):
			return o
	return e

func _sync_alignment(c: Dictionary, sh: Dictionary) -> bool:
	if not c.get("align_dirty", false):
		return false
	c.erase("align_dirty")
	sh.alignment = str(c.get("alignment", sh.get("alignment", "")))
	for k in ["align_shift", "lycanthropy"]:
		if c.get(k, null) is Dictionary and not c[k].is_empty():
			sh[k] = c[k].duplicate(true)
		else:
			sh.erase(k)
	for k in ["longevity_n", "age_shift"]:
		if int(c.get(k, 0)) != 0:
			sh[k] = int(c[k])
	return true

func _apply_sheet(c: Dictionary, sheet: Dictionary) -> void:
	_sync_alignment(c, sheet)
	var fresh := CombatantFactory.from_character(c.id, sheet, int(c.owner))
	var keep := ["id", "name", "owner", "team", "pos", "hp", "temp_hp", "init", "turn", "effects", "conc", "death", "ai",
		"form", "dead", "hidden", "ward", "acted", "toggles", "recharge", "summoner", "slots_used", "pact_used", "hd_used", "resources", "orphan",
		"wish_stress", "wish_stress_pending", "no_wish", "wish_dup"]
	var old_max := int(c.max_hp)
	var old_res: Dictionary = c.get("resources", {})
	var old_slots: Array = c.get("slots_used", [])
	for k in fresh:
		if not k in keep:
			c[k] = fresh[k]
	# Aid's boost and Harm's cut to the hit point maximum are still in force (they end with a long rest).
	# The DM's own change to the maximum (dm_edit max_hp) stays too.
	c.max_hp = maxi(1, int(fresh.max_hp) + int(c.get("aid_bonus", 0)) - int(c.get("max_hp_cut", 0)) + int(c.get("max_hp_adj", 0)))
	if int(c.hp) > 0:
		c.hp = clampi(int(c.max_hp) - (old_max - int(c.hp)), 1, int(c.max_hp))
	var used: Array = []
	for i in fresh.slots_max.size():
		used.append(mini(int(old_slots[i]) if i < old_slots.size() else 0, int(fresh.slots_max[i])))
	c.slots_used = used
	c.pact_used = mini(int(c.get("pact_used", 0)), int(fresh.pact_max))
	var res: Dictionary = {}
	for k in fresh.resources:
		var r: Dictionary = fresh.resources[k].duplicate()
		if old_res.has(k):
			var spent: int = int(old_res[k].max) - int(old_res[k].cur)
			r.cur = clampi(int(r.max) - spent, 0, int(r.max))
		res[k] = r
	c.resources = res
	var hd_used: Dictionary = {}
	for die in c.get("hd_used", {}):
		if fresh.hd_max.has(die):
			hd_used[die] = mini(int(c.hd_used[die]), int(fresh.hd_max[die]))
	c.hd_used = hd_used
	c.char_id = str(sheet.get("id", c.get("char_id", "")))

func _award_xp(targets: Array, amount: int, split: bool) -> void:
	if targets.is_empty() or amount == 0:
		return
	var each: int = amount / targets.size() if split else amount
	var names: PackedStringArray = []
	for t in targets:
		var sh: Dictionary = _sheet_of(t)
		var was := Progression.pending_levels(sh, "xp")
		sh.xp = maxi(0, int(sh.get("xp", 0)) + each)
		names.append(str(t.name))
		_store_for_owner(t, sh, "", {})
		if advancement() == "xp" and Progression.pending_levels(sh, "xp") > was:
			engine.log_line("[color=#ffd166][b]⬆ %s can level up![/b] (%d XP)[/color]" % [t.name, int(sh.xp)])
	engine.log_line("[color=#ffd166]%s %d XP%s: %s.[/color]" % ["Awarded" if each >= 0 else "Removed", absi(each), " each" if targets.size() > 1 else "", ", ".join(names)])
	_broadcast_sheets()

## XP for every defeated enemy not yet counted, shared among the party members still standing.
func _award_encounter_xp() -> void:
	var party: Array = engine.all_combatants().filter(func(t): return t.kind == "pc" and t.team == "party" and not t.get("dead", false) and sheets.has(t.id))
	var total := encounter_xp()
	if total <= 0 or party.is_empty():
		status.emit("No defeated enemies to award XP for.")
		return
	for o in engine.all_combatants():
		if _unawarded_kill(o):
			o.xp_awarded = true
	_award_xp(party, total, true)

## XP still to award for defeated enemies on the map.
func encounter_xp() -> int:
	var total := 0
	for o in engine.all_combatants():
		if _unawarded_kill(o):
			total += EncounterBuilder.monster_xp(Data.monster(str(o.monster_id)))
	return total

func _unawarded_kill(o: Dictionary) -> bool:
	return o.kind == "monster" and o.team == "enemy" and (o.dead or int(o.hp) <= 0) and not o.get("xp_awarded", false)

## Milestone: each target may take one more level. With XP advancement it tops their XP up to the next level.
func _grant_level(targets: Array) -> void:
	var names: PackedStringArray = []
	for t in targets:
		var sh: Dictionary = _sheet_of(t)
		var cur_allowed := Progression.allowed_level(sh, advancement())
		if cur_allowed >= Progression.MAX_LEVEL:
			continue
		var target: int = cur_allowed + 1
		if advancement() == "xp":
			sh.xp = maxi(int(sh.get("xp", 0)), Progression.xp_for_level(target))
		sh.level_cap = maxi(int(sh.get("level_cap", 0)), target)
		names.append("%s (level %d)" % [t.name, target])
		_store_for_owner(t, sh, "", {})
	if not names.is_empty():
		engine.log_line("[color=#ffd166][b]⬆ Level up![/b] The DM grants a new level to %s. Open the character sheet to level up.[/color]" % ", ".join(names))
	_broadcast_sheets()

# ================================================================ belongings and shops (Inventory)

## After every request: a PC whose pack or purse changed in play (loot, a potion drunk, a scroll read, a
## torch lit) has the change written to its sheet and saved by its owner.
func _sync_gear() -> void:
	var changed := false
	for c in engine.all_combatants():
		if c.kind != "pc" or not sheets.has(c.id) or not c.get("inventory", null) is Array:
			continue
		var sh: Dictionary = sheets[c.id]
		if _sync_alignment(c, sh):
			_store_for_owner(c, sh, "", {})
			changed = true
		# Armory chat 14: what the Deck of Many Things left on them, and experience it gave or took.
		var lg_now = c.get("legend", null)
		if lg_now is Dictionary and lg_now != sh.get("legend", {}):
			sh.legend = lg_now.duplicate(true)
			_store_for_owner(c, sh, "", {})
			c.gear_dirty = true
			changed = true
		if int(c.get("xp_gain", 0)) != 0:
			var xg := int(c.xp_gain)
			c.erase("xp_gain")
			_award_xp([c], xg, false)
		if int(c.get("xp_level", 0)) > 0:
			var lv_n := int(c.xp_level)
			c.erase("xp_level")
			var cur := int(sh.get("xp", 0))
			var to_lv := mini(20, Progression.level_for_xp(cur) + lv_n)
			var need := Progression.xp_for_level(to_lv) - cur
			if need > 0:
				_award_xp([c], need, false)
		if c.inventory == sh.get("inventory", []) and c.get("coins", {}) == sh.get("coins", {}) and c.get("manual_bonus", {}) == sh.get("manual_bonus", {}) and not c.get("gear_dirty", false):
			continue
		sh.inventory = c.inventory.duplicate(true)
		sh.coins = c.get("coins", {}).duplicate()
		sh.manual_bonus = c.get("manual_bonus", {}).duplicate()
		Inventory.sync_equipment(sh)
		c.load_lb = Inventory.carried_lb(c)
		# Weapons swapped (or an item changed what the character wields): attacks and AC come from the sheet again.
		if c.get("gear_dirty", false):
			c.erase("gear_dirty")
			_apply_sheet(c, sh)
		_store_for_owner(c, sh, "", {})
		changed = true
	if changed:
		_broadcast_sheets()

## A PC's changed belongings: rebuild its stats from the sheet (AC, attacks, magic items, load) and save.
func _commit_gear(c: Dictionary) -> void:
	var sh: Dictionary = _sheet_of(c)
	if sh.is_empty():
		return
	sh.inventory = c.inventory.duplicate(true)
	sh.coins = c.get("coins", {}).duplicate()
	Inventory.sync_equipment(sh)
	_apply_sheet(c, sh)
	engine.check_bladesong(c)
	_store_for_owner(c, sh, "", {})
	_broadcast_sheets()

## The shop the DM has open ({} when none). With `cid`, on an Adventure map: the town shop that character is
## standing in comes first (Adventure.shop_for).
func shop(cid := "") -> Dictionary:
	if cid != "" and Adventure.on(state):
		var ts: Dictionary = Adventure.shop_for(state, state.combatants.get(cid, {}))
		if not ts.is_empty():
			return ts
	var sh = state.get("shop", {})
	return sh if sh is Dictionary and sh.get("open", false) else {}

## A player equips, attunes, drops, packs, buys or sells (see Inventory.apply_op).
func _inventory_op(peer: int, c: Dictionary, req: Dictionary) -> void:
	if c.is_empty() or c.kind != "pc" or not sheets.has(c.id) or not can_control(peer, c):
		return
	var dm := dm_free(peer)
	var op := str(req.get("op", ""))
	var fighting: bool = state.in_combat
	if op in ["buy", "sell"]:
		if shop(c.id).is_empty():
			_tell(peer, "There's no shop open.")
			return
		if fighting and not dm:
			_tell(peer, "No shopping in the middle of a fight.")
			return
	if op in ["add", "coins"] and not dm:
		return
	var e := Inventory.find(c, str(req.get("uid", "")))
	if op == "read_map":
		# Armory chat 19: a map bought in a town marks the land round it on the 🌍 Map.
		if e.is_empty() or not Data.item(str(e.get("id", ""))).has("reveal"):
			return
		if not MapStream.enabled(state) or not Adventure.on(state):
			_tell(peer, "This map shows lands far from here: it's no help on this map.")
			return
		var shown := PlanetView.read_map(state.stream, e)
		e.map_read = true
		c.gear_dirty = true
		if shown.size == Vector2i.ZERO:
			_tell(peer, "Everything on that map is already on your 🌍 Map.")
		else:
			engine.log_line("[color=#ffd166]%s studies the %s and marks it on the 🌍 Map (%s across).[/color]" % [c.name, Inventory.display_name(e).to_lower(), WorldPainter._miles_text(float(shown.size.x) / WorldSpec.MILE)])
		return
	# In a fight (2014 rules, PHB p.146, 190): each weapon drawn or put away is an object interaction, the
	# first in a turn free and each more the Use an Object action; a shield on or off is an action; taking
	# something out of a bag of holding is an action. Dropping is free. See Inventory.hand_plan.
	var cost := ""
	var obj_cost := false
	if fighting and not dm and op == "move":
		if not engine.is_turn_of(c):
			_tell(peer, "Wait for your turn.")
			return
		cost = "action"
		if not engine.can_pay(c, "action"):
			_tell(peer, "That takes an action, and %s has none left." % c.name)
			return
	elif fighting and not dm and op in ["equip", "swap", "wset"]:
		var plan := Inventory.hand_plan(c, req, c.turn.get("obj_used", false))
		if plan.has("err"):
			_tell(peer, str(plan.err))
			return
		if not plan.free:
			if not engine.is_turn_of(c):
				_tell(peer, "Wait for your turn.")
				return
			if not plan.ok:
				_tell(peer, str(plan.why))
				return
			if int(plan.actions) > 0 and not engine.can_pay(c, "action"):
				_tell(peer, "%s %s has no action left." % [str(plan.why), c.name])
				return
			obj_cost = plan.obj
			cost = "action" if int(plan.actions) > 0 else ""
	# Armory chat 8: a taste of a potion in a fight is an object interaction (the turn's free one, else an action).
	if fighting and not dm and op == "taste":
		if not engine.is_turn_of(c):
			_tell(peer, "Wait for your turn.")
			return
		if c.turn.get("obj_used", false):
			if not engine.can_pay(c, "action"):
				_tell(peer, "Tasting it takes an action now, and %s has none left." % c.name)
				return
			cost = "action"
		else:
			obj_cost = true
	var unknown_was := Inventory.display_name(e).to_lower() if not e.is_empty() else ""
	# Magical Tinkering in a fight takes an action.
	if fighting and not dm and op == "tinker" and str(req.get("prop", "")) != "":
		if not engine.is_turn_of(c) or not engine.can_pay(c, "action"):
			_tell(peer, "Magical Tinkering takes an action on your turn.")
			return
		cost = "action"
	# Copying a spell takes game time (2 hours per level, 2 minutes with the Wizardly Quill): not if a raid or
	# the season's boss would arrive before the ink is dry.
	var copy_time := 0
	var copy_rest := false   # copied in a rest's restcasting pause: the time comes out of the 59:59
	if op == "copy" and not fighting and not e.is_empty():
		var csid := str(req.get("spell", "")) if e.get("book", null) is Array else str(e.get("spell", ""))
		copy_time = Inventory.copy_rounds(sheets[c.id], csid)
		GameCalendar.ensure(state)
		var due: int = GameCalendar.due_within(state, copy_time)
		if c.id in engine.resting().get("who", []):
			copy_rest = true
			due = -1
			if engine.rest_spent(c.id) + copy_time * 6 >= CombatEngine.REST_CAST_CAP:
				_tell(peer, "Copying that takes %s: only %s of the rest is left (an hour of activity interrupts it). Copy it after the rest." % [
					Inventory.copy_time_text(copy_time), CombatEngine.fmt_mmss(engine.rest_time_left(c.id))])
				return
		if due >= 0:
			_tell(peer, "No time to copy that (%s): something is coming in %s." % [GameCalendar.span_text(copy_time), GameCalendar.span_text(due)])
			return
	# Attunement waits for a rest unless the DM does it, or has switched on "attune without a rest".
	var ctx := {"in_combat": fighting, "shop": shop(c.id), "free": dm, "info": Inventory.sheet_info(sheets[c.id]),
		"attune_now": dm or bool(state.get("attune_free", false)), "sheet": sheets[c.id]}
	# Dropping in play leaves the item on the ground for someone else to pick up.
	var dropped := {}
	var was_in := str(e.get("in", "")) if not e.is_empty() else ""
	if op == "drop" and not dm and not e.is_empty() and Inventory.CS.lock_reason(e) != "":
		_tell(peer, Inventory.CS.lock_reason(e))
		return
	if op == "drop" and state.combatants.has(c.id) and not e.is_empty():
		dropped = Inventory.take(c, str(e.uid), int(req.get("qty", 0)))
		if dropped.is_empty():
			return
		_drop_pile(c, dropped)
	else:
		var err := Inventory.apply_op(c, req, ctx)
		if err != "":
			_tell(peer, err)
			return
		if c.has("rift"):
			Inventory.WT.open_rift(engine, c)   # armory chat 12: an extradimensional space put into another
		# Armory chat 14: a Bag of Devouring eats what's put in it, and may take the hand that reaches in.
		if c.has("bag_ate"):
			engine.log_line("[color=#ff9c8f]%s puts %s in the bag, and it is gone: something inside swallowed it.[/color]" % [c.name, str(c.bag_ate)])
			c.erase("bag_ate")
		if op == "move" and was_in != "" and str(req.get("into", "")) == "":
			var bag := Inventory.find(c, was_in)
			if Inventory.CS.is_devouring(bag):
				Inventory.CS.reach_in(engine, c, bag)
		if op == "attune":
			Inventory.CS.sync_attune(engine, c)
	if obj_cost:
		c.turn.obj_used = true
	if cost == "action":
		engine.pay(c, "action")
	match op:
		"buy":
			var probe := {"id": str(req.get("id", "")), "base": str(req.get("base", ""))}
			var qn := int(req.get("qty", 1))
			engine.log_line("[color=#ffd166]%s buys %s%s.[/color]" % [c.name, ("%d× " % qn) if qn > 1 else "", Inventory.display_name(probe)])
			# Armory chat 5: an animal, a cart or a boat comes out to the buyer instead of going in the pack.
			for i in qn:
				Hauling.after_buy(engine, c, str(req.get("id", "")))
		"sell":
			engine.log_line("[color=#ffd166]%s sells something to the %s.[/color]" % [c.name, str(shop(c.id).get("name", "shop"))])
		"drop":
			engine.log_line("%s drops %s." % [c.name, Inventory.display_name(dropped)])
		"equip":
			if fighting and e.get("eq", false):
				engine.log_line("%s readies the %s." % [c.name, Inventory.display_name(e).to_lower()])
		"swap":
			engine.log_line("%s swaps weapons: now holding %s." % [c.name, Inventory.set_text(Inventory.held(c, false))])
		"taste":
			var now := _found_entry(c, e)
			engine.log_line("[color=#c8a0ff]%s tastes the %s: it is %s.[/color]" % [c.name, unknown_was.trim_prefix("unknown "), Inventory._a(Inventory.display_name(now))])
		"study":
			if e.get("study", false):
				engine.log_line("[color=#a59cb5]%s will spend the next rest handling the %s to learn what it is.[/color]" % [c.name, unknown_was.trim_prefix("unknown ")])
		"copy":
			engine.log_line("[color=#c8a0ff]%s copies a spell: %s[/color]" % [c.name, str(ctx.get("result", ""))])
			if copy_rest:
				engine._rest_spend(c, copy_time * 6, "copying a spell")
			elif copy_time > 0:
				var from: String = GameCalendar.time_text(state)
				engine.pass_time(copy_time)
				engine.log_line("[color=#a59cb5]🕰 %s of copying (%s → %s, day %d).[/color]" % [GameCalendar.span_text(copy_time), from, GameCalendar.time_text(state), GameCalendar.day(state)])
		"infuse":
			var inf := str(req.get("infusion", ""))
			if inf == "":
				engine.log_line("[color=#c8a0ff]%s ends an infusion.[/color]" % c.name)
			elif inf == "replicate_magic_item":
				engine.log_line("[color=#c8a0ff]%s replicates a %s with an infusion.[/color]" % [c.name, str(Data.item(str(req.get("item", ""))).get("name", "magic item"))])
			else:
				engine.log_line("[color=#c8a0ff]%s infuses %s with %s.[/color]" % [c.name, Inventory.display_name(e) if not e.is_empty() else "an item", Data.pretty(inf)])
		"store":
			engine.log_line("[color=#c8a0ff]%s casts %s into the ring.[/color]" % [c.name, str(Data.spell(str(req.get("spell", ""))).get("name", "a spell"))])
		"ssi":
			engine.log_line("[color=#c8a0ff]%s stores %s in %s (Spell-Storing Item).[/color]" % [c.name, str(Data.spell(str(req.get("spell", ""))).get("name", "a spell")), Inventory.display_name(Inventory.find(c, str(req.get("uid", ""))))])
		"tinker":
			if str(req.get("prop", "")) != "":
				engine.log_line("%s tinkers with %s: it now %s (Magical Tinkering)." % [c.name, Inventory.display_name(e) if not e.is_empty() else "an object", str(Inventory.TINKER.get(str(req.prop), ""))])
		"attune":
			match str(e.get("pend", "")):
				"on":
					engine.log_line("[color=#c8a0ff]%s will attune to %s during the next short or long rest.[/color]" % [c.name, Inventory.display_name(e)])
				"off":
					engine.log_line("[color=#c8a0ff]%s will end attunement to %s during the next short or long rest.[/color]" % [c.name, Inventory.display_name(e)])
		"add":
			engine.log_line("[color=#ffd166]The DM gives %s %s.[/color]" % [c.name, Inventory.display_name({"id": str(req.get("id", "")), "base": str(req.get("base", "")), "spell": str(req.get("spell", ""))})])
	_commit_gear(c)

## Leave `entry` on the ground where `c` stands (a loot pile anyone can open).
func _drop_pile(c: Dictionary, entry: Dictionary) -> void:
	for o in MapObjects.at(state, c.pos):
		if str(o.get("k", "")) == "pile" and not o.get("opened", false):
			var l: Dictionary = o.get("loot", {})
			var g: Array = l.get("gear", [])
			g.append(entry)
			l.gear = g
			o.loot = l
			return
	MapObjects.place(engine, MapObjects.make("pile", c.pos, EngineBase.FLOOR, {"loot": {"gear": [entry]}}))

## Hand an item (uid, qty) or coins ({"coins": {...}}) to another party member. In a fight they must be
## within 5 ft, and it's your object interaction (an action if you've had it).
func _give(peer: int, c: Dictionary, to: Dictionary, req: Dictionary) -> void:
	if c.is_empty() or to.is_empty() or c.id == to.id or not can_control(peer, c) or to.kind != "pc" or not sheets.has(c.id) or not sheets.has(to.id):
		return
	var dm := dm_free(peer)
	if state.in_combat and not dm:
		if not engine.is_turn_of(c):
			_tell(peer, "Wait for your turn.")
			return
		if engine.dist(c, to) > 5:
			_tell(peer, "%s is too far away to hand things to (5 ft)." % to.name)
			return
		if c.turn.get("obj_used", false):
			if not engine.can_pay(c, "action"):
				_tell(peer, "Handing it over takes an action now, and %s has none left." % c.name)
				return
			engine.pay(c, "action")
		else:
			c.turn.obj_used = true
	var what := ""
	if req.get("coins", null) is Dictionary:
		var amt: Dictionary = {}
		var purse := Inventory.coins(c)
		for k in Inventory.COINS:
			var n := clampi(int(req.coins.get(k, 0)), 0, int(purse[k]))
			if n > 0:
				amt[k] = n
				purse[k] = int(purse[k]) - n
		if amt.is_empty():
			return
		Inventory.give_coins(to, amt)
		what = Inventory.fmt_coins(amt)
	else:
		var e := Inventory.find(c, str(req.get("uid", "")))
		if e.is_empty():
			return
		if not dm and Inventory.CS.lock_reason(e) != "":
			_tell(peer, Inventory.CS.lock_reason(e))
			return
		var part := Inventory.take(c, str(e.uid), int(req.get("qty", 0)))
		Inventory.add_entry(to, part)
		what = (("%d× " % int(part.qty)) if int(part.get("qty", 1)) > 1 else "") + Inventory.display_name(part)
	engine.log_line("%s gives %s %s." % [c.name, to.name, what])
	_commit_gear(c)
	_commit_gear(to)

## The log's note when a rest pauses for restcasting. `adventure`: no DM, the players finish it.
func _restcast_note(adventure: bool) -> void:
	engine.log_line("[color=#c8a0ff]🌙 Before the rest ends, each resting character has 59:59 for spells (Goodberry, Mage Armor, Longstrider...: the slots come back when it ends and the spells last from now; rituals take 10 minutes longer), downtime (crafting, copying spells, Fabricate...) and fighting: a full hour spoils the rest. Use the 🌙 Restcasting window (button at the top). %s[/color]" % (
		"Press ✔ Finish the rest there when everyone is done." if adventure else "The DM finishes the rest."))

## In Adventure mode, may `peer` end the rest in progress (it controls `c`, one of the resters)?
func _rests_here(peer: int, c) -> bool:
	return c is Dictionary and Adventure.on(state) and can_control(peer, c) and str(c.get("id", "")) in engine.resting().get("who", [])

## Downtime crafting (PHB p.187, see Crafting), outside a fight:
##   {"op": "start", "id", "qty"}   pay half the price in raw materials and start a project;
##   {"op": "work", "pid", "days", "owner"}   spend your downtime days on a project, yours or (owner: their
##                                  combatant id) a party member's: helping needs the same tool proficiency;
##   {"op": "rest_work", "pid", "owner", "minutes", "seconds"}   during a rest's restcasting pause: work on a
##                                  project for that long out of the character's 59:59 (8 hours = a day's work;
##                                  no downtime days spent, see Crafting.rest_work);
##   {"op": "abandon", "pid"}       give it up: the unused materials are sold back;
##   {"op": "fabricate", "id"}      cast Fabricate (lowest free slot of 4th level or higher) to make one item
##                                  or lot at once, without downtime (see Crafting.fab_problem).
func _craft(peer: int, c: Dictionary, req: Dictionary) -> void:
	if c.is_empty() or c.kind != "pc" or not sheets.has(c.id) or not can_control(peer, c):
		return
	if state.in_combat:
		_tell(peer, "Crafting is downtime work: not in the middle of a fight.")
		return
	var sh: Dictionary = sheets[c.id]
	match str(req.get("op", "")):
		"start":
			var id := str(req.get("id", ""))
			var qty := int(req.get("qty", 1))
			var why := Crafting.start_problem(sh, c, c.get("tools", []), id, qty)
			if why != "":
				_tell(peer, why)
				return
			var ssp := Crafting.split_cost(c, id, Crafting.materials_cp(id, qty))
			var p := Crafting.start(sh, c, id, qty)
			if p.is_empty():
				return
			engine.log_line("[color=#ffd166]🔨 %s starts crafting: %s (materials %s; %d day%s of work).[/color]" % [c.name, Crafting.describe(p).get_slice(":", 0),
				Crafting.split_text(ssp), Crafting.days_left(p), "" if Crafting.days_left(p) == 1 else "s"])
			_commit_gear(c)
		"work":
			var owner_c: Dictionary = engine.C(str(req.get("owner", c.id)))
			if owner_c.is_empty() or owner_c.kind != "pc" or not sheets.has(owner_c.id):
				return
			var osh: Dictionary = sheets[owner_c.id]
			var p := Crafting.project(osh, str(req.get("pid", "")))
			var days := int(req.get("days", 1))
			var why := Crafting.work_problem(sh, c, c.get("tools", []), p, days)
			if why != "":
				_tell(peer, why)
				return
			if Crafting.is_scroll(p):
				# Only the scribe writes a scroll, with the spell prepared on each day of the work (Xanathar's).
				if owner_c.id != c.id:
					_tell(peer, "Only its scribe can write a spell scroll.")
					return
				if not engine.knows_spell(c, str(p.spell)):
					_tell(peer, "You must have %s prepared on each day you work on the scroll." % str(Data.spell(str(p.spell)).get("name", p.spell)))
					return
			var used := Crafting.work(sh, p, days)
			var helping: bool = owner_c.id != c.id
			engine.log_line("[color=#ffd166]🔨 %s spends %s %s %s.[/color]" % [c.name, Crafting.fmt_halves(used if Crafting.is_scroll(p) else used * 2),
				"helping %s with" % owner_c.name if helping else "on", Crafting.describe(p)])
			if Crafting.finished(p):
				var made := Crafting.complete(osh, owner_c, str(p.pid))
				engine.log_line("[color=#7fdc7f][b]%s finishes %s %s.[/b][/color]" % [owner_c.name, "scribing" if Crafting.is_scroll(p) else "crafting", made])
				engine.sfx("pickup", owner_c.id)
			_commit_gear(c)
			if helping:
				_commit_gear(owner_c)
		"rest_work":
			var rowner: Dictionary = engine.C(str(req.get("owner", c.id)))
			if rowner.is_empty() or rowner.kind != "pc" or not sheets.has(rowner.id):
				return
			var rp := Crafting.project(sheets[rowner.id], str(req.get("pid", "")))
			var secs := int(req.get("minutes", 0)) * 60 + int(req.get("seconds", 0))
			var rwhy: String = Crafting.rest_work_problem(c, c.get("tools", []), rp)
			if rwhy == "" and Crafting.is_scroll(rp):
				if rowner.id != c.id:
					rwhy = "Only its scribe can write a spell scroll."
				elif not engine.knows_spell(c, str(rp.spell)):
					rwhy = "You must have %s prepared to work on the scroll." % str(Data.spell(str(rp.spell)).get("name", rp.spell))
			if rwhy == "":
				rwhy = engine.rest_task(c.id, secs, Crafting.describe(rp).get_slice(":", 0))
			if rwhy != "":
				_tell(peer, rwhy)
				return
			var gained := Crafting.rest_work(rp, secs)
			engine.log_line("[color=#ffd166]🔨 %s works on %s%s: %s.[/color]" % [c.name, Crafting.describe(rp),
				(" for %s" % rowner.name) if rowner.id != c.id else "", gained])
			if Crafting.finished(rp):
				var rmade := Crafting.complete(sheets[rowner.id], rowner, str(rp.pid))
				engine.log_line("[color=#7fdc7f][b]%s finishes %s %s.[/b][/color]" % [rowner.name, "scribing" if Crafting.is_scroll(rp) else "crafting", rmade])
				engine.sfx("pickup", rowner.id)
			_commit_gear(c)
			if rowner.id != c.id:
				_commit_gear(rowner)
		"scribe":
			var sid := str(req.get("spell", ""))
			var why: String = Crafting.scribe_problem(sh, c, sid, engine.knows_spell(c, sid), "arcana" in Rules.derive(sh).get("skill_prof", []))
			if why != "":
				_tell(peer, why)
				return
			var p: Dictionary = Crafting.start_scroll(sh, c, sid)
			engine.log_line("[color=#ffd166]📜 %s starts scribing a %s (inks and parchment %s; %s of work%s).[/color]" % [c.name, Crafting.scroll_name(p),
				Inventory.fmt_cp(int(p.paid)), Crafting.fmt_halves(int(p.need)), ", halved by the Wizardly Quill" if Crafting.is_master_scrivener(sh) else ""])
			_commit_gear(c)
		"scrivener":
			var sid := str(req.get("spell", ""))
			var why: String = Crafting.scrivener_problem(sh, c, sid)
			if why != "":
				_tell(peer, why)
				return
			var made: String = Crafting.scrivener_make(c, sid)
			engine.log_line("[color=#c8a0ff]🪶 %s touches the Wizardly Quill to blank parchment: %s.[/color]" % [c.name, made])
			engine.sfx("pickup", c.id)
			_commit_gear(c)
		"abandon":
			var p := Crafting.project(sh, str(req.get("pid", "")))
			if p.is_empty():
				return
			var nm := Crafting.describe(p).get_slice(":", 0)
			var ab := Crafting.abandon_back(p)
			var mat_nm := str(Data.item(str(p.get("mat", ""))).get("name", "")).to_lower()
			Crafting.abandon(sh, c, str(p.pid))
			var bits: PackedStringArray = []
			if int(ab.stock) > 0:
				bits.append("keeps the unused %d gp of %s" % [int(ab.stock), mat_nm])
			if int(ab.coins) > 0:
				bits.append("sells back the unused materials for %s" % Inventory.fmt_cp(int(ab.coins)))
			engine.log_line("[color=#a59cb5]%s gives up crafting %s%s.[/color]" % [c.name, nm, (" and " + " and ".join(bits)) if not bits.is_empty() else ""])
			_commit_gear(c)
		"artisans_blessing":
			var aid := str(req.get("id", ""))
			var awhy := Crafting.artisan_problem(c, aid, bool(state.get("in_combat", false)))
			# An hour-long ritual (Forge domain): a full hour of activity spoils a rest.
			if awhy == "" and c.id in engine.resting().get("who", []):
				awhy = "The Artisan's Blessing is an hour-long ritual: it would interrupt the rest. Do it after the rest ends."
			if awhy != "":
				_tell(peer, awhy)
				return
			var asp := Crafting.split_cost(c, aid, Crafting.artisan_cost(aid))
			var amade := Crafting.artisan_make(c, aid)
			if amade == "":
				return
			engine.spend_res(c, "channel_divinity")
			engine.log_line("[color=#7fdc7f]⚒ %s performs the Artisan's Blessing: metal (%s) flows into %s.[/color]" % [c.name, Crafting.split_text(asp), amade])
			engine.sfx("pickup", c.id)
			_commit_gear(c)
		"fabricate":
			var id := str(req.get("id", ""))
			var free := bool(state.get("fabricate_free", false))
			var slot := engine.lowest_slot(c, Crafting.FAB_LEVEL)
			var why := Crafting.fab_problem(c, c.get("tools", []), id, engine.knows_spell(c, Crafting.FAB_SPELL), slot, free, false)
			# During a rest's pause Fabricate's 10 minutes come out of the caster's 59:59.
			if why == "":
				why = engine.restcast_block(c, Data.spell(Crafting.FAB_SPELL))
			if why != "":
				_tell(peer, why)
				return
			engine._rest_spend(c, CombatEngine.cast_seconds(Data.spell(Crafting.FAB_SPELL)), "Fabricate")
			var cost := Crafting.fab_cost(id, free)
			var fsp := Crafting.split_cost(c, id, cost)
			var made := Crafting.fabricate(c, id, free)
			if made == "":
				return
			engine.spend_slot(c, slot)
			engine.log_line("[color=#7fdc7f]✨ %s casts Fabricate (level %d slot) and turns raw materials into %s%s.[/color]" % [c.name, slot, made,
				(" (materials %s)" % Crafting.split_text(fsp)) if cost > 0 else ""])
			engine.sfx("pickup", c.id)
			_commit_gear(c)

## The DM grants (or, with a negative number, takes back) days of downtime: time between adventures that the
## characters can spend crafting.
func _grant_downtime(targets: Array, days: int) -> void:
	if days == 0:
		return
	var names: Array = []
	for t in targets:
		var sh: Dictionary = _sheet_of(t)
		if sh.is_empty():
			continue
		sh.downtime = maxi(0, Crafting.downtime(sh) + days)
		names.append("%s (%d)" % [t.name, int(sh.downtime)])
		_store_for_owner(t, sh, "", {})
	if names.is_empty():
		return
	if days > 0:
		engine.log_line("[color=#ffd166]⏳ The DM grants %d day%s of downtime: %s. Spend them crafting (🔨 Crafting).[/color]" % [days, "" if days == 1 else "s", ", ".join(names)])
	else:
		engine.log_line("[color=#a59cb5]The DM takes back %d day%s of downtime: %s.[/color]" % [-days, "" if days == -1 else "s", ", ".join(names)])
	_broadcast_sheets()

## Store things in (or take them from) a storage chest within 5 ft: {"obj", "op": "put" | "take", "uid", "qty"}
## for an item (qty 0 = the whole stack) or {"obj", "op": "put" | "take", "coins": {...}} for coins. In a fight
## each one is your object interaction on your turn (then an action), like handing something over.
func _stash(peer: int, c: Dictionary, req: Dictionary) -> void:
	if c.is_empty() or c.kind != "pc" or not sheets.has(c.id) or not can_control(peer, c):
		return
	var o := MapObjects.holder(state, str(req.get("obj", "")))
	if o.is_empty() or not MapObjects.is_storage(o):
		_tell(peer, "There's no chest there to store things in.")
		return
	var dm := dm_free(peer)
	if not dm and not MapObjects._in_reach(engine, c, o, 5):
		_tell(peer, "%s has to stand next to the %s (within 5 ft)." % [c.name, MapObjects.name_of(o).to_lower()])
		return
	var op := str(req.get("op", ""))
	if not op in ["put", "take", "take_all"]:
		return
	var store := MapObjects.store_of(o)
	var fighting: bool = state.in_combat
	# Take all (the loot window): everything in one object interaction, and none at all right after opening it
	# (the opening was the interaction, as it was when opening took everything at once).
	if op == "take_all":
		if MapObjects.store_empty(o):
			return
		if fighting and not dm and str(c.turn.get("opened_obj", "")) != str(o.get("id", "")):
			if not engine.is_turn_of(c):
				_tell(peer, "Wait for your turn.")
				return
			if c.turn.get("obj_used", false):
				if not engine.can_pay(c, "action"):
					_tell(peer, "That takes an action now (you've had your free object interaction), and %s has none left." % c.name)
					return
				engine.pay(c, "action")
			else:
				c.turn.obj_used = true
		var got := MapObjects.take_all(store, c)
		engine.log_line("%s takes %s from the %s." % [c.name, got, MapObjects.name_of(o).to_lower()])
		_keep_store(o)
		engine.sfx("pickup", c.id)
		_drop_empty_pile(o)
		_commit_gear(c)
		return
	var src: Dictionary = c if op == "put" else store
	var dst: Dictionary = store if op == "put" else c
	var e := {}
	if not req.get("coins", null) is Dictionary:
		e = Inventory.find(src, str(req.get("uid", "")))
		if e.is_empty():
			return
		if op == "put":
			var why := Inventory.stash_problem(e, fighting)
			if why != "":
				_tell(peer, why)
				return
			# A disk's 500 lb, an animal's carrying capacity (and its packs) (Hauling).
			var lwhy: String = Hauling.load_problem(engine, o, e, int(req.get("qty", 0)))
			if lwhy != "":
				_tell(peer, lwhy)
				return
	# Taking from what you opened this very turn rides on the opening's interaction (the loot window).
	var just_opened: bool = op == "take" and str(c.get("turn", {}).get("opened_obj", "")) == str(o.get("id", ""))
	if fighting and not dm and not just_opened:
		if not engine.is_turn_of(c):
			_tell(peer, "Wait for your turn.")
			return
		if c.turn.get("obj_used", false):
			if not engine.can_pay(c, "action"):
				_tell(peer, "That takes an action now (you've had your free object interaction), and %s has none left." % c.name)
				return
			engine.pay(c, "action")
		else:
			c.turn.obj_used = true
	if op == "put" and req.get("coins", null) is Dictionary:
		var cwhy: String = Hauling.load_problem(engine, o, {}, 0, req.coins)
		if cwhy != "":
			_tell(peer, cwhy)
			return
	var what := ""
	if req.get("coins", null) is Dictionary:
		var moved := Inventory.transfer_coins(src, dst, req.coins)
		if moved.is_empty():
			return
		what = Inventory.fmt_coins(moved)
	else:
		var n := int(req.get("qty", 0))
		var have := int(e.get("qty", 1))
		var moved := Inventory.transfer(src, dst, str(e.uid), n)
		if moved.is_empty():
			return
		var qn := have if n <= 0 or n >= have else n
		what = (("%d× " % qn) if qn > 1 else "") + Inventory.display_name(moved)
	var chest := MapObjects.name_of(o).to_lower()
	if op == "put":
		engine.log_line("%s puts %s in the %s." % [c.name, what, chest])
	else:
		engine.log_line("%s takes %s from the %s." % [c.name, what, chest])
	# Tack in an owned animal's packs is fitted: barding's AC, a military saddle (Hauling).
	Hauling.refresh_beast(o)
	engine.sfx("pickup", c.id)
	_drop_empty_pile(o)
	_commit_gear(c)
	_keep_store(o)

## Armory chats 26-27: a chest the party built, or a dug-up cache, keeps what is in it with the world (endless maps).
func _keep_store(o: Dictionary) -> void:
	if MapStream.enabled(state) and (o.get("built", false) or str(o.get("k", "")) == "cache") and MapObjects.list(state).has(o):
		DetailPaint.record_object(engine, o)

## A loot pile emptied through the loot window is gone (a chest stays, to store things in).
func _drop_empty_pile(o: Dictionary) -> void:
	if str(o.get("k", "")) == "pile" and MapObjects.store_empty(o):
		MapObjects.list(state).erase(o)

## The "use_object" request. False when nothing happened (nothing to send).
func _use_object(peer: int, c: Dictionary, req: Dictionary) -> bool:
	var aid := str(req.get("aid", ""))
	var at = req.get("at", null)
	if not at is Vector2i:
		return false
	var a: Dictionary = engine.find_action(c, aid)
	if a.is_empty() or str(a.get("kind", "")) != "object":
		return false
	var probe: Dictionary = a.duplicate()
	probe.id = str(a.get("fast_hands", aid))
	var o: Dictionary = MapObjects.target_at(engine, c, probe, at)
	if o.is_empty():
		_tell(peer, "There's nothing there to %s." % str(a.get("name", "use")).to_lower())
		return false
	var rng := int(a.get("range", 5))
	if not MapObjects._in_reach(engine, c, o, rng):
		var outside: bool = _outside_fight(c)
		if not req.get("walk", false) or (state.in_combat and not outside):
			_tell(peer, "The %s is out of reach." % MapObjects.name_of(o).to_lower())
			return false
		if not _walk_up_to(peer, c, o, rng):
			_tell(peer, "%s can't find a way to the %s." % [c.name, MapObjects.name_of(o).to_lower()])
			return true   # it may have walked part of the way
	if _outside_fight(c):
		_join_initiative(c)
		_tell(peer, "%s joins the fight: wait for its turn." % c.name)
		return true
	engine.interactive = not _should_auto(c)
	engine.execute(c.id, aid, {"cell": at, "window": bool(req.get("window", true))})
	engine.interactive = false
	return true

## Walk `c` (out of a fight) to the nearest square from which it reaches object `o`, as a "move" request would.
func _walk_up_to(peer: int, c: Dictionary, o: Dictionary, rng: int) -> bool:
	var reach_ft: int = maxi(5, rng)
	var spots: Array = []
	var r: int = maxi(1, reach_ft / 5)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var q: Vector2i = o.pos + Vector2i(dx, dy)
			if q == o.pos or not engine.in_bounds(q) or engine.blocks_move(q) or not engine.creature_at(q).is_empty():
				continue
			if not engine.los_cells(q, o.pos):
				continue
			spots.append(q)
	spots.sort_custom(func(p, q): return Vector2(p - c.pos).length() < Vector2(q - c.pos).length())
	for q in spots.slice(0, 6):
		var ev0: int = engine.events.size()
		var to: Vector2i = q
		if not _backstage and c.get("team", "") == "party" and MapStream.enabled(state):
			var shift: Vector2i = _stream_update(engine.events, [to])
			to += shift
			o = MapObjects.by_id(state, str(o.get("id", ""))) if o.has("id") else o
		if engine.move(c, to, true, false):
			Follow.after_party_move(engine, c, Follow.walked_since(engine, c, ev0), func(x): return can_control(peer, x))
			if not state.in_combat:
				_walk_time(ev0)
		if MapObjects._in_reach(engine, c, o, rng):
			return true
	return false

## The DM opens, changes or closes the shop.
func _set_shop(req: Dictionary) -> void:
	if not req.get("open", false):
		if not shop().is_empty():
			engine.log_line("[color=#a59cb5]%s closes.[/color]" % str(state.shop.get("name", "The shop")))
		state.shop = {}
		return
	var kind := str(req.get("kind", "general"))
	if not Inventory.SHOPS.has(kind):
		kind = "general"
	var magic_max := str(req.get("magic_max", "uncommon"))
	if not magic_max in Inventory.RARITIES:
		magic_max = "uncommon"
	var was_open := not shop().is_empty()
	var old: Dictionary = shop()
	var nm := str(req.get("name", "")).strip_edges().left(40)
	# Updating an open shop of the same kind keeps the DM's own stock changes and limited quantities.
	var same: bool = was_open and str(old.get("kind", "")) == kind and str(old.get("magic_max", "")) == magic_max
	state.shop = {"open": true, "kind": kind, "name": nm if nm != "" else str(Inventory.SHOPS[kind].name),
		"markup": clampi(int(req.get("markup", 100)), 10, 1000), "buyback": clampi(int(req.get("buyback", 50)), 0, 100),
		"magic_buyback": clampi(int(req.get("magic_buyback", 25)), 0, 100),
		"magic_max": magic_max, "stock": old.stock.duplicate() if same else Inventory.shop_stock(kind, magic_max),
		"qty": old.get("qty", {}).duplicate() if same else {}}
	# A magic shop starts with its own list of named scrolls; the DM can change it in Shop stock.
	if same and old.get("scrolls", null) is Dictionary:
		state.shop.scrolls = old.scrolls.duplicate()
	elif kind == "magic":
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		state.shop.scrolls = Inventory.roll_scrolls(rng, magic_max, rng.randi_range(6, 10))
	if not was_open:
		engine.log_line("[color=#ffd166]🛒 %s is open for business. Click 🛒 Shop under your portrait to buy and sell.[/color]" % state.shop.name)

## The DM adds an item to the open shop's stock (qty > 0: only that many; 0: as many as anyone wants) or
## takes one off the shelves.
func _shop_stock(req: Dictionary) -> void:
	var sh: Dictionary = shop()
	var id := str(req.get("id", ""))
	if sh.is_empty() or Data.item(id).is_empty():
		status.emit("Open a shop first." if sh.is_empty() else "Unknown item.")
		return
	if not sh.get("qty", null) is Dictionary:
		sh.qty = {}
	# A spell scroll goes on the shop's list of named scrolls ("Random spell": one of that level picked for it).
	if Data.item(id).has("scroll"):
		_shop_scroll_stock(sh, id, req)
		return
	var nm := str(Data.item(id).get("name", id))
	if str(req.get("op", "add")) == "remove":
		sh.stock.erase(id)
		sh.qty.erase(id)
		engine.log_line("[color=#a59cb5]%s no longer sells %s.[/color]" % [str(sh.name), nm])
		return
	if not id in sh.stock:
		sh.stock.append(id)
	var n := int(req.get("qty", 0))
	if n > 0:
		sh.qty[id] = mini(n, 9999)
	else:
		sh.qty.erase(id)
	engine.log_line("[color=#ffd166]%s now sells %s%s.[/color]" % [str(sh.name), nm, (" (%d in stock)" % n) if n > 0 else ""])

## The DM adds a named scroll to the open shop's list (spell "": a random one of the item's level; qty 0: one)
## or takes it off (spell "": every scroll of that level).
func _shop_scroll_stock(sh: Dictionary, id: String, req: Dictionary) -> void:
	if not sh.get("scrolls", null) is Dictionary:
		sh.scrolls = {}
	# Old shops sold blank scrolls by level: those rows go once the shop has a named list.
	for i in 6:
		sh.stock.erase("spell_scroll_%d" % i)
	var lv := int(Data.item(id).scroll.level)
	var sid := str(req.get("spell", ""))
	if sid != "" and (Data.spell(sid).is_empty() or Inventory.scroll_id_for(sid) != id):
		status.emit("That spell isn't of the scroll's level.")
		return
	if str(req.get("op", "add")) == "remove":
		var gone: Array = []
		for k in sh.scrolls.keys():
			if k == sid or (sid == "" and int(Data.spell(k).get("level", -1)) == lv):
				gone.append(Data.spell(k).get("name", k))
				sh.scrolls.erase(k)
		if not gone.is_empty():
			engine.log_line("[color=#a59cb5]%s no longer sells scrolls of %s.[/color]" % [str(sh.name), ", ".join(gone)])
		return
	if sid == "":
		var pool: Array = Inventory.scroll_spell_pool(lv).filter(func(x): return not sh.scrolls.has(x))
		if pool.is_empty():
			status.emit("No more spells of that level to put on scrolls.")
			return
		sid = str(pool[randi() % pool.size()])
	sh.scrolls[sid] = clampi(int(req.get("qty", 0)), 1, 99) if int(req.get("qty", 0)) > 0 else 1
	engine.log_line("[color=#ffd166]%s now sells scrolls of %s (%d).[/color]" % [str(sh.name), str(Data.spell(sid).name), int(sh.scrolls[sid])])

## The DM rolls a new random list of scrolls for the open shop (req.n of them, up to the shop's magic rarity)
## or clears the list.
func _shop_scrolls(req: Dictionary) -> void:
	var sh: Dictionary = shop()
	if sh.is_empty():
		status.emit("Open a shop first.")
		return
	for i in 6:
		sh.stock.erase("spell_scroll_%d" % i)
	if str(req.get("op", "roll")) == "clear":
		sh.scrolls = {}
		engine.log_line("[color=#a59cb5]%s has no scrolls for sale now.[/color]" % str(sh.name))
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	sh.scrolls = Inventory.roll_scrolls(rng, str(sh.get("magic_max", "uncommon")), clampi(int(req.get("n", 8)), 1, 30))
	var names: PackedStringArray = []
	for pair in Inventory.shop_scrolls(sh):
		names.append(str(Data.spell(pair[0]).name))
	engine.log_line("[color=#ffd166]%s has new scrolls: %s.[/color]" % [str(sh.name), ", ".join(names)])

## What the shopkeeper where character `cid` stands says about where to buy a scroll of `sid` (Adventure mode).
func scroll_rumour(cid: String, sid: String) -> String:
	var c: Dictionary = state.combatants.get(cid, {})
	if c.is_empty() or not c.get("pos", null) is Vector2i:
		return ""
	return Adventure.scroll_rumour(state, c.pos, sid)

## The DM shares out the coins the chosen characters (or the whole party) carry, evenly, coin by coin.
func _split_coins(targets: Array) -> void:
	if targets.size() < 2:
		status.emit("Choose two or more characters (or none, for the whole party) to split coins between.")
		return
	var totals := Inventory.split_coins(targets)
	for t in targets:
		_commit_gear(t)
	engine.log_line("[color=#ffd166]The DM splits the party's coins (%s) evenly between %s.[/color]" % [Inventory.fmt_coins(totals),
		", ".join(targets.map(func(t): return str(t.name)))])

## The DM hands out items or coins (treasure, rewards) to the chosen characters.
func _dm_give(targets: Array, req: Dictionary) -> void:
	var names: PackedStringArray = []
	var probe := {"id": str(req.get("id", "")), "base": str(req.get("base", "")), "spell": str(req.get("spell", "")), "dtype": str(req.get("dtype", ""))}
	for t in targets:
		if req.get("coins", null) is Dictionary:
			Inventory.give_coins(t, req.coins)
		else:
			var addop := {"op": "add", "id": probe.id, "qty": int(req.get("qty", 1)), "base": probe.base,
				"spell": probe.spell, "dtype": probe.dtype}
			# A spellbook with spells in it: named ones, or random wizard spells up to a level.
			for k in ["book", "book_level", "book_n", "owner"]:
				if req.has(k):
					addop[k] = req[k]
			var err := Inventory.apply_op(t, addop, {"free": true})
			if err != "":
				status.emit(err)
				return
		names.append(str(t.name))
		_commit_gear(t)
	if names.is_empty():
		return
	var what := ""
	if req.get("coins", null) is Dictionary:
		what = Inventory.fmt_coins(req.coins)
	else:
		var qn := int(req.get("qty", 1))
		what = (("%d× " % qn) if qn > 1 else "") + Inventory.display_name(probe)
	engine.log_line("[color=#ffd166]The DM gives %s: %s.[/color]" % [", ".join(names), what])

# ================================================================ handouts, notes and the journal
# Handouts: a picture and/or text the DM shows to everyone or to chosen characters. Each screen keeps a list of
# the handouts it was shown (my_handouts) to open again; the host keeps them all (handouts) and saves them with
# the game, and a player who joins later gets theirs. A handout picture travels like a map picture (by the
# hash of its bytes, see "background pictures over the network"). Who a handout is for is kept by character id,
# so it still reaches them next session.
# The DM's notes: a page of notes per scene and a campaign journal, saved with the game, never sent to players.
# A journal entry ticked "Players see this" is shown to everyone (state.journal) as a shared page.

const HANDOUT_TEXT_MAX := 8000
const NOTE_MAX := 20000
const JOURNAL_MAX := 400
var handouts := {}            # server: id -> {"id", "title", "text", "image", "to": [character ids] (empty: everyone), "at"}
var handout_order: Array = []
var journal: Array = []       # server: [{"id", "title", "text", "shared", "at"}], oldest first
var scene_notes := {}         # server: scene id ("" when the game has no scene book) -> text
var my_handouts: Array = []   # this screen: the handouts it may open, oldest first
var _table_seq := 0

func _clear_table() -> void:
	handouts = {}
	handout_order = []
	journal = []
	scene_notes = {}
	my_handouts = []
	_whispers = []
	_table_seq = 0

func _table_id(prefix: String) -> String:
	_table_seq += 1
	return "%s%d" % [prefix, _table_seq]

## The character ids `peer` plays (on the map now).
func _peer_char_ids(peer: int) -> Array:
	var out: Array = []
	for c in engine.all_combatants():
		if c.get("kind", "") == "pc" and int(c.get("owner", 1)) == peer and str(c.get("char_id", "")) != "":
			out.append(str(c.char_id))
	return out

## The handouts `peer` may open: all of them for the DM.
func handouts_for(peer: int) -> Array:
	var mine := _peer_char_ids(peer)
	var out: Array = []
	for id in handout_order:
		var h: Dictionary = handouts.get(id, {})
		if h.is_empty():
			continue
		if peer == 1 or h.to.is_empty() or h.to.any(func(cid): return str(cid) in mine):
			out.append({"id": str(h.id), "title": str(h.title), "text": str(h.text), "image": str(h.image), "to": h.to.duplicate()})
	return out

## Send every screen (or just `only`) its handouts; `show` pops that one up on the screens it is for.
func _push_handouts(show := "", only := 0) -> void:
	for p in players.keys():
		if only != 0 and int(p) != only:
			continue
		var list := handouts_for(int(p))
		var pop := show if list.any(func(h): return h.id == show) else ""
		if int(p) == 1 or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
			my_handouts = list
			handouts_changed.emit()
			continue
		if not int(p) in multiplayer.get_peers():
			continue
		for h in list:
			if str(h.image) != "":
				_offer_bg(str(h.image), int(p))
		_rpc_handouts.rpc_id(int(p), list, pop)

@rpc("authority", "reliable")
func _rpc_handouts(list: Array, show: String) -> void:
	my_handouts = []
	for h in list:
		if h is Dictionary and h.has("id"):
			my_handouts.append({"id": str(h.id), "title": str(h.get("title", "")).left(120), "text": str(h.get("text", "")).left(HANDOUT_TEXT_MAX),
				"image": str(h.get("image", "")), "to": h.get("to", []) if h.get("to", []) is Array else []})
	handouts_changed.emit()
	if show != "":
		for h in my_handouts:
			if h.id == show:
				handout_shown.emit(h)

## The shared journal pages, as players see them.
func _publish_journal() -> void:
	var out: Array = []
	for e in journal:
		if e.get("shared", false):
			out.append({"id": str(e.id), "title": str(e.title), "text": str(e.text)})
	if out.is_empty():
		state.erase("journal")
	else:
		state.journal = out

## The scene the DM's notes go with: the scene being edited backstage, else the party's ("" with no scene book).
func notes_scene() -> String:
	if edit_scene != "":
		return edit_scene
	return active_scene

## dm_handout / dm_journal / dm_note (see _handle_op). DM only.
func _table_op(req: Dictionary) -> void:
	match str(req.type):
		"dm_handout":
			var id := str(req.get("id", ""))
			match str(req.get("op", "")):
				"add", "edit":
					var h: Dictionary = handouts.get(id, {}) if str(req.op) == "edit" else {}
					if str(req.op) == "edit" and h.is_empty():
						return
					if h.is_empty():
						id = _table_id("h")
						h = {"id": id, "at": int(Time.get_unix_time_from_system())}
						handouts[id] = h
						handout_order.append(id)
					h.title = str(req.get("title", h.get("title", ""))).strip_edges().left(120)
					if h.title == "":
						h.title = "Handout"
					h.text = str(req.get("text", h.get("text", ""))).left(HANDOUT_TEXT_MAX)
					var img := str(req.get("image", h.get("image", "")))
					h.image = img if img == "" or CharacterStore.has_bg(img) else ""
					var to = req.get("targets", h.get("to", []))
					h.to = to.map(func(x): return str(x)).slice(0, 40) if to is Array else []
					var show: bool = str(req.op) == "add" and bool(req.get("on", true))
					_push_handouts(id if show else "")
					if show:
						engine.log_line("[color=#ffd166]📜 The DM shows %s a handout: %s.[/color]" % [_handout_audience(h), str(h.title).replace("[", "(")])
				"show":
					if not handouts.has(id):
						return
					_push_handouts(id)
					engine.log_line("[color=#ffd166]📜 The DM shows %s a handout: %s.[/color]" % [_handout_audience(handouts[id]), str(handouts[id].title).replace("[", "(")])
				"remove":
					if not handouts.has(id):
						return
					handouts.erase(id)
					handout_order.erase(id)
					_push_handouts()
				_:
					return
		"dm_journal":
			var id := str(req.get("id", ""))
			var at := -1
			for i in journal.size():
				if str(journal[i].id) == id:
					at = i
			match str(req.get("op", "")):
				"add":
					if journal.size() >= JOURNAL_MAX:
						return
					journal.append({"id": _table_id("j"), "title": str(req.get("title", "")).strip_edges().left(120), "text": str(req.get("text", "")).left(NOTE_MAX),
						"shared": bool(req.get("on", false)), "at": int(Time.get_unix_time_from_system())})
				"edit":
					if at < 0:
						return
					var e: Dictionary = journal[at]
					e.title = str(req.get("title", e.title)).strip_edges().left(120)
					e.text = str(req.get("text", e.text)).left(NOTE_MAX)
					if req.has("on"):
						e.shared = bool(req.on)
				"remove":
					if at < 0:
						return
					journal.remove_at(at)
				_:
					return
			_publish_journal()
		"dm_note":
			var sid := str(req.get("scene", notes_scene()))
			var txt := str(req.get("text", "")).left(NOTE_MAX)
			if txt.strip_edges() == "":
				scene_notes.erase(sid)
			else:
				scene_notes[sid] = txt
	_save_dirty = true
	notes_changed.emit()

## "everyone" or the names of the characters a handout is for.
func _handout_audience(h: Dictionary) -> String:
	if h.get("to", []).is_empty():
		return "everyone"
	var names: Array = []
	for cid in h.to:
		var c := _pc_on_map(str(cid))
		if not c.is_empty():
			names.append(str(c.name))
		elif roster.has(str(cid)):
			names.append(str(roster[str(cid)].get("sheet", {}).get("name", "?")))
	return ", ".join(names) if not names.is_empty() else "nobody here yet"

## The characters a handout can be for: [{"id", "name", "here"}], those on the map first, then the away list.
func handout_people() -> Array:
	var out: Array = []
	var seen := {}
	for c in engine.all_combatants():
		if c.get("kind", "") == "pc" and str(c.get("char_id", "")) != "" and not seen.has(str(c.char_id)):
			seen[str(c.char_id)] = true
			out.append({"id": str(c.char_id), "name": str(c.name), "here": true})
	for id in roster:
		if not seen.has(str(id)):
			out.append({"id": str(id), "name": str(roster[id].get("sheet", {}).get("name", "?")), "here": false})
	return out

## The table's records as saved with the game.
func _table_record() -> Dictionary:
	var hs: Array = []
	for id in handout_order:
		if handouts.has(id):
			hs.append(handouts[id].duplicate(true))
	return {"handouts": hs, "journal": journal.duplicate(true), "notes": scene_notes.duplicate(), "seq": _table_seq}

## Put saved handouts, journal and notes back, checked.
func _load_table(t) -> void:
	_clear_table()
	if not t is Dictionary:
		return
	_table_seq = int(t.get("seq", 0))
	for h in t.get("handouts", []):
		if h is Dictionary and str(h.get("id", "")) != "" and not handouts.has(str(h.id)):
			var id := str(h.id)
			var to: Array = []
			if h.get("to", []) is Array:
				for x in h.to:
					to.append(str(x))
			handouts[id] = {"id": id, "title": str(h.get("title", "Handout")).left(120), "text": str(h.get("text", "")).left(HANDOUT_TEXT_MAX),
				"image": str(h.get("image", "")), "to": to, "at": int(h.get("at", 0))}
			handout_order.append(id)
	for e in t.get("journal", []):
		if e is Dictionary and str(e.get("id", "")) != "" and journal.size() < JOURNAL_MAX:
			journal.append({"id": str(e.id), "title": str(e.get("title", "")).left(120), "text": str(e.get("text", "")).left(NOTE_MAX),
				"shared": bool(e.get("shared", false)), "at": int(e.get("at", 0))})
	var n = t.get("notes", {})
	if n is Dictionary:
		for k in n:
			if str(n[k]).strip_edges() != "":
				scene_notes[str(k)] = str(n[k]).left(NOTE_MAX)
	_publish_journal()
	my_handouts = handouts_for(1)
	handouts_changed.emit()

# ---------------------------------------------------------------- pings
# Anyone can ping a square: everyone's map shows a ring there for a moment. The host passes it on (at most a few
# a second from each player).

const PING_GAP_MS := 400
var _last_ping := {}   # server: peer -> Time.get_ticks_msec() of their last ping

func ping(cell: Vector2i) -> void:
	if is_server():
		_ping_in(1, cell)
	elif multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_ping_in.rpc_id(1, cell)

@rpc("any_peer", "unreliable_ordered")
func _rpc_ping_in(cell) -> void:
	if not is_server() or not cell is Vector2i:
		return
	var peer := multiplayer.get_remote_sender_id()
	if players.has(peer):
		_ping_in(peer, cell)

func _ping_in(peer: int, cell: Vector2i) -> void:
	if not engine.in_bounds(cell) or (peer == 1 and is_backstage()):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_ping.get(peer, -100000)) < PING_GAP_MS:
		return
	_last_ping[peer] = now
	var who := str(players.get(peer, {}).get("name", my_name))
	var col := "#ffd166"
	for c in engine.all_combatants():
		if c.get("kind", "") == "pc" and int(c.get("owner", 1)) == peer:
			col = str(c.get("color", col))
			break
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_ping.rpc(cell, who, col)
	else:
		pinged.emit(cell, who, col)

@rpc("authority", "call_local", "unreliable_ordered")
func _rpc_ping(cell: Vector2i, who: String, col: String) -> void:
	pinged.emit(cell, who, col)

# ---------------------------------------------------------------- shared ruler
# While someone measures with the ruler (R), everyone else sees it too, faded, with their name. The host passes it
# on (a few dozen times a second at most); from = (-1, -1) takes it away. Screens drop a ruler that hasn't moved
# for a few seconds, so one lost message can't leave it on the map.

const RULER_GAP_MS := 30
var _last_ruler := {}   # server: peer -> Time.get_ticks_msec() of their last ruler update

func share_ruler(from: Vector2i, to: Vector2i) -> void:
	if is_server():
		_ruler_in(1, from, to)
	elif multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_rpc_ruler_in.rpc_id(1, from, to)

@rpc("any_peer", "unreliable_ordered")
func _rpc_ruler_in(from, to) -> void:
	if not is_server() or not from is Vector2i or not to is Vector2i:
		return
	var peer := multiplayer.get_remote_sender_id()
	if players.has(peer):
		_ruler_in(peer, from, to)

func _ruler_in(peer: int, from: Vector2i, to: Vector2i) -> void:
	var clear := from == Vector2i(-1, -1)
	if not clear and (not engine.in_bounds(from) or not engine.in_bounds(to)):
		return
	if peer == 1 and is_backstage():
		return
	var now := Time.get_ticks_msec()
	if not clear and now - int(_last_ruler.get(peer, -100000)) < RULER_GAP_MS:
		return
	_last_ruler[peer] = now
	if not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return   # a solo game: nobody else to show it to
	var who := str(players.get(peer, {}).get("name", my_name))
	var col := "#ffd166"
	for c in engine.all_combatants():
		if c.get("kind", "") == "pc" and int(c.get("owner", 1)) == peer:
			col = str(c.get("color", col))
			break
	_rpc_ruler.rpc(peer, from, to, who, col)

@rpc("authority", "call_local", "unreliable_ordered")
func _rpc_ruler(peer: int, from: Vector2i, to: Vector2i, who: String, col: String) -> void:
	if multiplayer.get_unique_id() == peer:
		return   # the one measuring draws its own ruler
	ruler_shared.emit(peer, from, to, who, col)

# ================================================================ remembered join and host details
# user://settings.cfg [join]: the last address, port, name, password and characters a join worked with (the
# Join screen fills itself in from them), plus the id this machine gives each premade. [host]: the DM's name,
# port and UPnP choice.

const SETTINGS := "user://settings.cfg"
var _premade_ids := {}

static func join_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var out := {}
	for k in ["ip", "name", "password", "char", "char_name", "extra", "extra_name"]:
		out[k] = str(cfg.get_value("join", k, ""))
	out.port = int(cfg.get_value("join", "port", DEFAULT_PORT))
	return out

func save_join_settings(j: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	for k in ["ip", "name", "password", "char", "char_name", "extra", "extra_name"]:
		cfg.set_value("join", k, str(j.get(k, "")))
	cfg.set_value("join", "port", int(j.get("port", DEFAULT_PORT)))
	cfg.save(SETTINGS)

static func host_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	return {"name": str(cfg.get_value("host", "name", "")), "port": int(cfg.get_value("host", "port", DEFAULT_PORT)),
		"upnp": bool(cfg.get_value("host", "upnp", true))}

static func save_host_settings(d: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	for k in d:
		cfg.set_value("host", str(k), d[k])
	cfg.save(SETTINGS)

## The id this machine always gives a premade (by its name), so the DM's game knows the character again after
## a dropped connection or in the next session. Tests (remember_join off) keep theirs in memory only.
func premade_id(nm: String) -> String:
	if _premade_ids.has(nm):
		return str(_premade_ids[nm])
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var ids = cfg.get_value("join", "premade_ids", {})
	if not ids is Dictionary:
		ids = {}
	var id := str(ids.get(nm, ""))
	if id == "":
		id = CharacterStore.new_id()
		if remember_join:
			ids[nm] = id
			cfg.set_value("join", "premade_ids", ids)
			cfg.save(SETTINGS)
	_premade_ids[nm] = id
	return id

# ================================================================ opening the port (UPnP)
# Players outside the DM's home reach the game through the DM's router. With "Open the port on my router" the
# host asks the router (UPnP) to pass the game's port through, on a thread so the screen doesn't freeze, and
# gives it back when the game closes. net_info says how it went, for the Party tab: "trying", "open", "behind"
# (the router said yes but sits behind another one, often the internet provider's, so outsiders still can't get
# in), "failed" or "off".

var _upnp: UPNP
var _upnp_thread: Thread
var _upnp_port := 0

func open_port(port: int) -> void:
	if _upnp_thread != null:
		return
	net_info.upnp = "trying"
	net_info.why = ""
	net_info_changed.emit()
	_upnp_thread = Thread.new()
	_upnp_thread.start(_upnp_work.bind(port))

## On the thread: find the router, ask it for the port, and ask it for the public address.
func _upnp_work(port: int) -> void:
	var u := UPNP.new()
	var res := {"port": port, "ok": false, "why": "", "public": ""}
	var err := u.discover(2000, 2, "InternetGatewayDevice")
	var gw: UPNPDevice = u.get_gateway() if err == UPNP.UPNP_RESULT_SUCCESS else null
	if gw == null or not gw.is_valid_gateway():
		res.why = "no router on this network answered (UPnP is switched off on the router, or the network doesn't allow it)"
	else:
		var m := u.add_port_mapping(port, port, "Dicehollow", "UDP", 0)
		if m != UPNP.UPNP_RESULT_SUCCESS:
			m = u.add_port_mapping(port, port, "Dicehollow", "UDP", 86400)
		if m == UPNP.UPNP_RESULT_SUCCESS:
			res.ok = true
			res.public = u.query_external_address()
		else:
			res.why = upnp_text(m)
	call_deferred("_upnp_done", res, u)

static func upnp_text(code: int) -> String:
	match code:
		UPNP.UPNP_RESULT_CONFLICT_WITH_OTHER_MAPPING:
			return "the router has already given that port to another computer: pick another port"
		UPNP.UPNP_RESULT_NOT_AUTHORIZED:
			return "the router refused (its UPnP is set to read-only)"
		UPNP.UPNP_RESULT_NO_GATEWAY, UPNP.UPNP_RESULT_NO_DEVICES:
			return "no router on this network answered"
	return "the router said no (UPnP code %d)" % code

func _upnp_done(res: Dictionary, u: UPNP) -> void:
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if role != "dm" or int(net_info.get("port", -1)) != int(res.port):
		# The game closed (or moved port) while the router was being asked: give the port straight back.
		if res.ok:
			u.delete_port_mapping(int(res.port), "UDP")
		return
	var pub := str(res.public)
	if res.ok:
		_upnp = u
		_upnp_port = int(res.port)
		net_info.public = pub
		if pub == "" or is_private_ip(pub):
			net_info.upnp = "behind"
			net_info.why = "your router opened the port, but it sits behind another router (often your internet provider's), so players outside still can't reach you"
		else:
			net_info.upnp = "open"
	else:
		net_info.upnp = "failed"
		net_info.why = str(res.why)
	net_info_changed.emit()
	match str(net_info.upnp):
		"open":
			status.emit("Your router opened port %d. Players outside your home join with %s (port %d): see the Party tab." % [int(res.port), pub, int(res.port)])
		"behind":
			status.emit("Port %d: %s. Use Tailscale instead (see the Party tab)." % [int(res.port), str(net_info.why)])
		_:
			status.emit("Couldn't open port %d on your router: %s. Players at home can still join; for players elsewhere see the Party tab." % [int(res.port), str(net_info.why)])

## Give the router its port back (the game is closing). Waits for a request still under way.
func close_port() -> void:
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if _upnp != null:
		_upnp.delete_port_mapping(_upnp_port, "UDP")
		_upnp = null
	net_info = {}

## This machine's network addresses players could use: IPv4, not loopback. Tailscale ones start with 100.64-127.
static func local_addresses() -> Array:
	var out: Array = []
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254"):
			out.append(ip)
	return out

static func is_tailscale(ip: String) -> bool:
	var p := ip.split(".")
	return p.size() == 4 and p[0] == "100" and int(p[1]) >= 64 and int(p[1]) <= 127

## An address only reachable inside a home or a provider's network (not from the internet).
static func is_private_ip(ip: String) -> bool:
	var p := ip.split(".")
	if p.size() != 4:
		return false
	var a := int(p[0])
	var b := int(p[1])
	return a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31) or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254)

# ================================================================ NPCs and quests (see Quests)
# NPCs stand on the map (MapObjects kinds "npc" and "board"); a party creature within Quests.TALK_FT talks with one
# (npc_talk), takes on the work it offers (quest_accept), and hands it in (quest_turn_in) to whoever is waiting
# for it. Adventure NPCs make their work up the first time someone talks to them; the DM writes quests by hand
# (dm_quest) and edits NPCs (dm_npc). After every request the game checks the goals (_quest_tick) and, on an
# Adventure map, puts down the monsters (and the chest) of a quest whose goal has come onto the map.

## The NPC a request points at: req.npc (its nid) or req.at (its cell).
func _req_npc(req: Dictionary) -> Dictionary:
	if str(req.get("npc", "")) != "":
		return Quests.npc_by_nid(state, str(req.npc))
	if req.get("at", null) is Vector2i:
		return Quests.npc_at(state, req.at)
	return {}

## npc_talk {cid, npc}: one of your creatures talks with an NPC within reach. In Adventure mode the NPC makes up
## the work it has. False when nothing changed.
func _npc_talk(peer: int, c: Dictionary, req: Dictionary) -> bool:
	var o := _req_npc(req)
	if o.is_empty() or (Quests.secret_npc(o) and peer != 1):
		return false
	if peer != 1 and (not can_control(peer, c) or not Quests.in_reach(engine, c, o)):
		_tell(peer, "Walk up to %s to talk." % Quests.npc_name(o))
		return false
	return not Quests.ensure_offers(engine, o).is_empty()

## quest_accept / quest_turn_in / quest_abandon {cid, qid, npc}.
func _quest_op(peer: int, c: Dictionary, req: Dictionary) -> bool:
	var q := Quests.by_id(state, str(req.get("qid", "")))
	if q.is_empty() or c.is_empty() or not can_control(peer, c) or str(c.get("team", "")) != "party":
		return false
	var o := _req_npc(req)
	match str(req.type):
		"quest_accept":
			if Quests.status_of(q) != "offered" or o.is_empty() or str(o.get("nid", "")) != str(q.get("giver", "")):
				return false
			if peer != 1 and not Quests.in_reach(engine, c, o):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(o))
				return false
			Quests.accept(engine, q, c)
		"quest_turn_in":
			if not Quests.status_of(q) in ["active", "ready"] or o.is_empty():
				return false
			if peer != 1 and not Quests.in_reach(engine, c, o):
				_tell(peer, "Walk up to %s first." % Quests.npc_name(o))
				return false
			var why := Quests.handin_problem(engine, q, o, c)
			if why != "":
				_tell(peer, why)
				return false
			_pay_quest(q, c, Quests.npc_name(o))
		"quest_abandon":
			if not Quests.status_of(q) in ["active", "ready"]:
				return false
			Quests.abandon(engine, q)
			engine.log_line("[color=#a59cb5]📜 The party gives up on %s. %s still has it on offer.[/color]" % [str(q.title), str(q.get("giver_name", "Its giver"))])
		_:
			return false
	return true

## The party's characters on the map (alive), who share a quest's gold and XP.
func _quest_party() -> Array:
	return engine.all_combatants().filter(func(t): return t.kind == "pc" and t.team == "party" and not t.get("dead", false))

## Quest `q` is done: its item handed over, the reward paid. Gold is shared among the party's characters on the
## map, items go to whoever handed it in (`c`), bonus XP is shared like an encounter's.
func _pay_quest(q: Dictionary, c: Dictionary, from_name: String) -> void:
	var r: Dictionary = Quests.complete(engine, q)
	engine.log_line("[color=#ffd166][b]🏆 Quest complete: %s![/b][/color]" % str(q.title))
	if str(q.get("done_text", "")) != "":
		engine.log_line("[color=#e8dcc0][i]%s[/i][/color]" % str(q.done_text).replace("[", "[lb]"))
	var pcs := _quest_party()
	if pcs.is_empty() and not c.is_empty():
		pcs = [c]
	var gp := int(r.get("gp", 0))
	if gp > 0 and not pcs.is_empty():
		var each: int = gp / pcs.size()
		var extra: int = gp % pcs.size()
		for i in pcs.size():
			Inventory.give_cp(pcs[i], (each + (1 if i < extra else 0)) * 100)
		engine.log_line("[color=#ffd166]💰 %s pays %d gp%s.[/color]" % [from_name, gp, (" (about %d gp each)" % each) if pcs.size() > 1 else ""])
	var to: Dictionary = c if not c.is_empty() else (pcs[0] if not pcs.is_empty() else {})
	var got: PackedStringArray = []
	if not to.is_empty():
		for e in r.get("items", []):
			var ent := Inventory.add_entry(to, e)
			if not ent.is_empty():
				got.append(Inventory.display_name(ent))
		if not got.is_empty():
			to.gear_dirty = true
			engine.log_line("[color=#ffd166]🎁 %s also receives %s.[/color]" % [str(to.name), ", ".join(got)])
	var xp := int(r.get("xp", 0))
	var who: Array = pcs.filter(func(t): return sheets.has(t.id))
	if xp > 0 and not who.is_empty():
		_award_xp(who, xp, true)
	engine.sfx("victory")

## dm_npc {at | npc, params}: change an NPC on the map (name, title, portrait, greeting, story, hidden).
func _dm_npc(req: Dictionary) -> bool:
	var o := _req_npc(req)
	if o.is_empty() or not req.get("params", null) is Dictionary:
		return false
	var p: Dictionary = req.params.duplicate()
	p.erase("nid")   # quests point at it
	Quests.clean_npc_into(o, p)
	for q in Quests.list(state):
		if str(q.get("giver", "")) == str(o.nid):
			q.giver_name = Quests.npc_name(o)
		if str(q.get("target", {}).get("to", "")) == str(o.nid):
			q.target.to_name = Quests.npc_name(o)
	return true

## dm_quest {op, qid, params, status, obj}: the DM's quests.
##   save — write a new quest (qid "") or change one (params: title, giver, intro, goal, done_text, dm_note,
##          reward, target); status — set its status (offered → active gives a parcel to the first party member);
##   complete — hand it in for the party (the reward is paid); delete; place — put its item in container `obj`.
func _dm_quest(req: Dictionary) -> bool:
	var q := Quests.by_id(state, str(req.get("qid", "")))
	var p: Dictionary = req.get("params", {}) if req.get("params", null) is Dictionary else {}
	match str(req.get("op", "")):
		"save":
			if q.is_empty():
				q = Quests.make_custom(state, p)
				status.emit("Quest written: %s." % str(q.title))
			else:
				Quests.apply_edit(state, q, p)
		"status":
			var to := str(req.get("status", ""))
			if q.is_empty() or not to in Quests.STATUSES or to == Quests.status_of(q):
				return false
			var was := Quests.status_of(q)
			var pcs := _quest_party()
			if to == "active" and was == "offered" and not pcs.is_empty():
				Quests.accept(engine, q, pcs[0])
			else:
				q.status = to
			match to:
				"ready":
					engine.log_line("[color=#ffd166]📜 [b]%s[/b]: done! Go back to %s for the reward.[/color]" % [str(q.title), str(q.get("giver_name", "whoever asked"))])
				"failed":
					engine.log_line("[color=#ff9c8f]📜 [b]%s[/b] has failed.[/color]" % str(q.title))
				"done":
					engine.log_line("[color=#ffd166]📜 [b]%s[/b] is over.[/color]" % str(q.title))
		"complete":
			if q.is_empty() or Quests.status_of(q) == "done":
				return false
			var pcs2 := _quest_party()
			var giver := Quests.npc_by_nid(state, str(q.get("giver", "")))
			_pay_quest(q, pcs2[0] if not pcs2.is_empty() else {}, Quests.npc_name(giver) if not giver.is_empty() else (str(q.get("giver_name", "")) if str(q.get("giver_name", "")) != "" else "The DM"))
		"delete":
			if q.is_empty():
				return false
			Quests.list(state).erase(q)
			status.emit("Quest deleted: %s." % str(q.title))
		"place":
			var o := MapObjects.by_id(state, str(req.get("obj", "")))
			if q.is_empty() or o.is_empty() or not MapObjects.kind(o).get("container", false):
				return false
			var item := str(q.get("target", {}).get("item", ""))
			var loot: Dictionary = o.get("loot", {})
			var gear: Array = loot.get("gear", [])
			gear.append({"id": Quests.QUEST_ITEM, "qty": 1, "label": item if item != "" else "Quest item", "quest": str(q.id)})
			loot.gear = gear
			o.loot = loot
			status.emit("%s is in the %s now." % [item if item != "" else "The quest item", MapObjects.name_of(o).to_lower()])
		_:
			return false
	return true

## After each request: quest goals met (or lost), and on an Adventure map the monsters of a quest whose goal has
## come onto the map.
func _quest_tick(events: Array) -> void:
	if _backstage or not is_server() or Quests.list(state).is_empty():
		return
	var before: int = engine.events.size()
	for q in Quests.due_spawns(state):
		_spawn_quest(q)
	# A chest that went with dropped ground is back when its ground is.
	for q in Quests.lost_chests(engine, roster.values().map(func(e): return [e.get("c", {}).get("inventory", []), e.get("companions", [])])):
		if _place_quest_chest(q):
			engine.log_line("[color=#ffd166]📜 %s: %s is still here, in a chest by the camp.[/color]" % [str(q.title), str(q.target.get("item", "what you came for"))])
	for line in Quests.update(engine):
		engine.log_line(line)
	# (The opening's steps follow its quest: the same request that finishes the job moves it on.)
	if Adventure.on(state):
		for line in Opening.tick(engine):
			engine.log_line(line)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before))

## Put an Adventure quest's monsters down around its goal (the named leader of a bounty first), and the chest
## holding the item to recover.
func _spawn_quest(q: Dictionary) -> void:
	var t: Dictionary = q.target
	var at := Quests.target_cell(state, q)
	if at.x < 0:
		return
	t.spawned = true
	var named := false
	var i := 0
	for m in t.get("mids", []):
		for n in int(m[1]):
			var probe := CombatantFactory.from_monster("probe", str(m[0]))
			var spot := _fit_near(probe, at + Vector2i((i % 3) * 2 - 2, (i / 3) * 2 - 1))
			i += 1
			if not _fits(probe, spot, "", true) or not MapStream.medium_ok(engine, probe, spot):
				continue
			var mc: Dictionary = engine.C(add_monster(str(m[0]), spot))
			mc.quest = str(q.id)
			mc.group = "q" + str(q.id)
			if not named and str(t.get("boss", "")) != "" and str(m[0]) == str(t.get("boss_mid", m[0])):
				mc.name = str(t.boss)
				named = true
	if Quests.goal_kind(q) == "fetch" and Quests.carrier(engine, str(q.id)).is_empty() and not Quests.item_on_map(state, str(q.id)):
		_place_quest_chest(q)
	# Where they hole up looks the part: a camp, a den, haunted ground, named on the map (not a random patch of woods).
	var open := func(p: Vector2i) -> bool:
		return engine.in_bounds(p) and engine.cell(p) == EngineBase.FLOOR and engine.creature_at(p).is_empty() and MapObjects.at(state, p).is_empty() \
			and not state.get("props", []).any(func(pr): return int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y)
	var camp: Array = Quests.camp_props(q, at, open)
	if not camp.is_empty():
		var props: Array = state.get("props", [])
		props.append_array(camp)
		state.props = props
		var cname := Quests.camp_name(q)
		if cname != "":
			var labels: Array = state.get("labels", [])
			labels.append({"text": cname, "x": float(at.x) + 0.5, "y": float(at.y) - 3.5, "kind": "place", "sid": "", "style": "human"})
			state.labels = labels
	engine.log_line("[color=#ffd166]📜 %s: you're getting close. The %s is marked on the map.[/color]" % [str(q.title), "lair" if Quests.goal_kind(q) == "fetch" else "quarry"])

## After every request (server): a fight in reach of a town brings out its watch (Adventure.watch_turn_out), who join
## the fight at once.
func _watch_tick(events: Array) -> void:
	if _backstage or not is_server() or not Adventure.on(state) or not state.in_combat:
		return
	var before: int = engine.events.size()
	for id in Adventure.watch_turn_out(engine):
		var g: Dictionary = engine.C(str(id))
		if not g.is_empty() and not g.id in state.order:
			_join_initiative(g)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before))

## Put the chest with fetch quest `q`'s item down near its goal, on the nearest open floor. Once the party has had
## it open, it holds only the item. False when there is no room.
func _place_quest_chest(q: Dictionary) -> bool:
	var t: Dictionary = q.target
	var at := Quests.target_cell(state, q)
	if at.x < 0:
		return false
	for r in range(2, 13):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := at + Vector2i(dx, dy)
				if not engine.in_bounds(p) or engine.cell(p) != EngineBase.FLOOR or not engine.creature_at(p).is_empty() or not MapObjects.at(state, p).is_empty():
					continue
				var rng := RandomNumberGenerator.new()
				rng.seed = hash([str(q.id), "chest"])
				var loot: Dictionary = {} if bool(t.get("chest", false)) else MapObjects.roll_loot(rng, int(q.get("danger", 1)), false)
				var gear: Array = loot.get("gear", [])
				gear.append({"id": Quests.QUEST_ITEM, "qty": 1, "label": str(t.get("item", "Quest item")), "quest": str(q.id)})
				loot.gear = gear
				return not MapObjects.place(engine, MapObjects.make("chest", p, EngineBase.FLOOR, {"loot": loot})).is_empty()
	return false

# ================================================================ the calendar (see GameCalendar)

## Walking outside a fight takes time: the party creatures that walked since event `ev0` (followers too).
## `extra`: {"all": feet} more for everyone who walked: a wagon dragged through woods is difficult terrain, so
## the party's walk takes twice as long for those squares (Hauling.after_moves).
func _walk_time(ev0: int, extra: Dictionary = {}) -> void:
	if not is_server() or _backstage:
		return
	var feet := {}
	for i in range(ev0, engine.events.size()):
		var e = engine.events[i]
		if e is Dictionary and str(e.get("t", "")) == "move" and not e.get("haul", false):
			var p: Array = e.get("path", [])
			if p.size() > 1:
				feet[str(e.cid)] = float(feet.get(str(e.cid), 0.0)) + float(p.size() - 1) * 5.0
	if float(extra.get("all", 0.0)) > 0.0:
		for cid in feet:
			feet[cid] = float(feet[cid]) + float(extra.all)
	GameCalendar.walk(engine, feet)

## Rounds of waiting for "hour", or until "dawn" (05:00), "morning" (08:00), "noon", "dusk" (18:00), "night"
## (20:00) or "midnight".
func _wait_rounds(what: String) -> int:
	match what:
		"hour": return GameCalendar.HOUR
		"dawn": return GameCalendar.rounds_until_hour(state, 5)
		"morning": return GameCalendar.rounds_until_hour(state, 8)
		"noon": return GameCalendar.rounds_until_hour(state, 12)
		"dusk": return GameCalendar.rounds_until_hour(state, 18)
		"night": return GameCalendar.rounds_until_hour(state, 20)
		"midnight": return GameCalendar.rounds_until_hour(state, 0)
	return 0

## The party waits (no rest): a raid or boss due on the way cuts the wait short and arrives.
func _wait(what: String, who: String) -> void:
	GameCalendar.ensure(state)
	var n := _wait_rounds(what)
	if n <= 0:
		return
	var from: String = GameCalendar.time_text(state)
	var cut: int = GameCalendar.due_within(state, n)
	engine.pass_time(n if cut < 0 else cut)
	engine.log_line("[color=#a59cb5]⏳ %s %s (%s → %s, day %d).[/color]" % [(who + " has the party wait") if who != "" else "The party waits",
		"an hour" if what == "hour" else "until " + what, from, GameCalendar.time_text(state), GameCalendar.day(state)])
	if cut >= 0:
		engine.log_line("[color=#ff9c8f][b]The wait is cut short![/b] Something is coming.[/color]")

## The DM's calendar settings: "events" (raids and bosses on), "light" (the time of day sets the light),
## "raid_every" (days), "season_days".
func _calendar_settings(req: Dictionary) -> void:
	var cal: Dictionary = GameCalendar.ensure(state)
	var now := int(state.get("clock", 0))
	if req.has("raid_every"):
		cal.raid_every = clampi(int(req.raid_every), 1, 30)
		if not cal.get("raid", {}).get("warned", false):
			cal.next_raid = GameCalendar.raid_due(cal, now)
	if req.has("season_days"):
		cal.season_days = clampi(int(req.season_days), 3, 90)
		if not cal.get("boss", {}).get("warned", false):
			cal.next_boss = GameCalendar.boss_due(cal, now)
			if not cal.get("raid", {}).get("warned", false):
				cal.next_raid = GameCalendar.raid_due(cal, now)
	if req.has("events"):
		var on := bool(req.events)
		if on and not cal.get("events", false):
			# Switched back on: the schedule starts again from now.
			for k in ["next_raid", "next_boss", "raid", "boss"]:
				cal.erase(k)
			GameCalendar.schedule(state, cal)
		cal.events = on
		engine.log_line("[color=#a59cb5]📅 Raids and season bosses are %s.[/color]" % ("on: listen for the warnings" if on else "off"))
	if req.has("food"):
		cal.food = bool(req.food)
		cal.erase("fed_day")   # counting starts from today
		engine.log_line("[color=#a59cb5]📅 %s[/color]" % ("Food and water are tracked (PHB): each character eats a day's rations and drinks a gallon of water a day, taken from the packs at the day's end." if cal.food else "Food and water are no longer tracked."))
	if req.has("light"):
		cal.light = bool(req.light)
		cal.erase("lit")
		engine.log_line("[color=#a59cb5]📅 %s[/color]" % ("The time of day now sets the light." if cal.light else "The time of day no longer changes the light."))

## After each request: the light of the time of day, warnings, raids and bosses arriving, and a beaten boss's hoard.
func _calendar_tick(events: Array) -> void:
	if _backstage or not is_server() or not state.get("cal", null) is Dictionary:
		return
	var before: int = engine.events.size()
	var r: Dictionary = GameCalendar.tick(engine)
	if str(r.light) in Lighting.AMBIENTS:
		state.light = str(r.light)
	for line in r.lines:
		engine.log_line(line)
	for a in r.beaten:
		if str(a.get("kind", "")) == "boss":
			_boss_hoard(a)
	for t in r.alerts:
		engine.events.append({"t": "cal_alert", "text": str(t), "kind": "warn"})
	if not r.spawn.is_empty():
		_spawn_event(r.spawn)
	if not is_same(events, engine.events):
		events.append_array(engine.events.slice(before))
	_season_check(events)

## A raid or a season boss arrives: its monsters a little way off from the party, and the fight begins.
func _spawn_event(sp: Dictionary) -> void:
	var picks: Array = sp.get("picks", [])
	if picks.is_empty():
		return
	var center: Vector2i = GameCalendar.party_center(engine)
	# Armory chat 28: a raid on the party's stronghold comes at its gate, and its garrison turns out.
	var hold: Dictionary = MapObjects.HOLD.by_id(state, str(sp.get("hold", "")))
	if hold.is_empty():
		hold = MapObjects.HOLD.hold_at(engine, center)
	if str(sp.get("hold", "")) != "" and not hold.is_empty():
		center = MapObjects.HOLD.gate_out(engine, hold)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var probe0 := CombatantFactory.from_monster("probe", str(picks[0].mid))
	var anchor := Vector2i(-1, -1)
	var at_gate := str(sp.get("hold", "")) != "" and not hold.is_empty()
	for tries in 80:
		var rad := (rng.randi_range(9, 15) if tries < 50 else rng.randi_range(4, 8)) if not at_gate else rng.randi_range(0, 5)
		var ang := rng.randf() * TAU
		var p := center + Vector2i((Vector2(cos(ang), sin(ang)) * rad).round())
		if engine.in_bounds(p) and engine.cell(p) == EngineBase.FLOOR and _fits(probe0, p, "", true) and MapObjects.at(state, p).is_empty():
			anchor = p
			break
	if anchor.x < 0:
		anchor = _fit_near(probe0, center + Vector2i(5, 0))
	var ids: Array = []
	var i := 0
	var named := false
	for pk in picks:
		for n in int(pk.count):
			var probe := CombatantFactory.from_monster("probe", str(pk.mid))
			var spot := _fit_near(probe, anchor + Vector2i((i % 4) * 2 - 3, (i / 4) * 2 - 1))
			i += 1
			if not _fits(probe, spot, "", true):
				continue
			var mc: Dictionary = engine.C(add_monster(str(pk.mid), spot))
			if mc.is_empty():
				continue
			mc.group = "ev%d" % int(sp.get("seq", 0))
			mc.cal_event = str(sp.kind)
			if str(sp.kind) == "boss" and not named and str(pk.mid) == str(sp.get("boss_mid", "")) and str(sp.get("boss", "")) != "":
				mc.name = str(sp.boss)
				named = true
			ids.append(str(mc.id))
	if ids.is_empty():
		engine.log_line("[color=#a59cb5](%s couldn't find a way to you this time.)[/color]" % str(sp.name))
		return
	GameCalendar.arrived(state, sp, ids)
	engine.log_line("[color=#ff9c8f][b]%s[/b] %s[/color]" % [str(sp.arrive), ("— " + str(sp.name)) if str(sp.kind) == "boss" else "(%s)" % str(sp.name)])
	engine.events.append({"t": "cal_alert", "text": str(sp.arrive), "kind": "arrive"})
	# Armory chat 29: raiders from 5th level bring a battering ram to the stronghold's gate.
	if at_gate:
		MapObjects.SIEGE.raid_ram(engine, hold, ids, int(sp.get("level", 1)))
	var guards: Array = MapObjects.HOLD.muster(engine, hold) if not hold.is_empty() else []
	if not guards.is_empty():
		engine.log_line("[color=#ffd166]🏰 The garrison of %s turns out: %d guards fight beside you.[/color]" % [str(hold.name), guards.size()])
	if state.in_combat:
		for id in ids + guards:
			_join_initiative(engine.C(str(id)))
		return
	if Adventure.on(state):
		var only: Array = ids.duplicate() + guards
		for c in engine.all_combatants():
			if c.get("team", "") == "party" and c.has("pos") and engine.alive(c) and Vector2(c.pos).distance_to(Vector2(anchor)) <= 30.0:
				only.append(str(c.id))
		engine.start_combat([], only)
	else:
		engine.start_combat([])
	_ai_hold = {}
	_maybe_run_ai.call_deferred()

## A season boss is slain: its hoard, where it fell (rich coin, and a magic item: rare from 11th level).
func _boss_hoard(a: Dictionary) -> void:
	var at := Vector2i(-1, -1)
	for id in a.get("ids", []):
		var c: Dictionary = engine.C(str(id))
		if not c.is_empty() and c.get("pos", null) is Vector2i:
			at = c.pos
			break
	if at.x < 0:
		at = GameCalendar.party_center(engine)
	var best := Vector2i(-1, -1)
	for r in range(0, 7):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var p := at + Vector2i(dx, dy)
				if best.x < 0 and maxi(absi(dx), absi(dy)) == r and engine.in_bounds(p) and engine.cell(p) == EngineBase.FLOOR \
						and engine.creature_at(p).is_empty() and MapObjects.at(state, p).is_empty():
					best = p
	if best.x < 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var lvl := int(a.get("level", 1))
	var loot := MapObjects.roll_loot(rng, lvl, true)
	var gear: Array = loot.get("gear", [])
	gear.append_array(Adventure.magic_item(rng, "rare" if lvl >= 11 else "uncommon"))
	loot.gear = gear
	MapObjects.place(engine, MapObjects.make("chest", best, EngineBase.FLOOR, {"loot": loot}))
