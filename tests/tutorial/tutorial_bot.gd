extends Node
## A stand-in player for the tutorial videos: joins 127.0.0.1:<port> as <name> with starter hero <index>,
## hands its character to the AI so its turns play themselves, and quits after a while.
## Args (after --): <port> <player name> <premade index>

var who := ""

func _log(t: String) -> void:
	var f := FileAccess.open("user://bot_%s.log" % who, FileAccess.READ_WRITE if FileAccess.file_exists("user://bot_%s.log" % who) else FileAccess.WRITE)
	f.seek_end()
	f.store_line(t)
	f.close()

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var port := int(a[0])
	who = str(a[1])
	_log("start " + str(a))
	var ch: Dictionary = CharacterStore.starters()[int(a[2])].duplicate(true)
	ch.name = str(ch.name).replace("[Premade] ", "")
	get_tree().create_timer(900.0).timeout.connect(func(): get_tree().quit())
	Session.status.connect(func(t): _log("status: " + t))
	Session.joined.connect(func():
		_log("joined")
		await get_tree().create_timer(1.5).timeout
		for c in Session.state.get("combatants", {}).values():
			if int(c.get("owner", 0)) == multiplayer.get_unique_id():
				Session.request({"type": "set_ai", "cid": c.id, "on": true}))
	Session.join_failed.connect(func(r): _log("join failed: " + r); get_tree().quit())
	Session.session_ended.connect(func(r): _log("ended: " + r); get_tree().quit())
	_log("join -> %s" % Session.join("127.0.0.1", port, who, ch, ""))
