class_name WorldShare
extends RefCounted
## World Painter VII (armory chat 24): sharing. A painted world leaves the game in two ways.
## 1. As a file or a line of text to hand to a friend (export / import): {"format", "v", "game", "gen", "name", "seed",
##    "spec"} as JSON (a .dhworld file, readable) or the same packed small (a "DHW1:" line for a message or the
##    clipboard, which is what a phone uses). Import checks the format and its version (a world from a newer
##    Dicehollow is turned away, not half read), cleans the spec and saves it in the worlds library under a free name.
## 2. As the host's live world reaching the players (multiplayer): the spec travels once, then only its changed parts
##    (the top-level keys: dials, paint, realm...), and never carries spec.detail, the DM's square-level edits (hidden
##    objects, secret NPCs, monster groups), which the host replays over the ground itself. Clients never get the DM's
##    full map: what a player's screen shows is what the host sends of the ground, as before.

const FORMAT := "dicehollow-world"
const VERSION := 1
const PREFIX := "DHW1:"
const EXT := "dhworld"
const MAX_TEXT := 24 * 1024 * 1024
## Spec parts a player-side painter or the host's live edit may not change (they fix the world's shape and start).
const LOCKED := ["mode", "size", "edge", "miles", "nseed", "origin", "start", "fixed"]

# ================================================================ files and text

## The world as plain JSON text (what a .dhworld file holds).
static func pack(nm: String, sd: int, sp: Dictionary) -> String:
	return JSON.stringify({"format": FORMAT, "v": VERSION, "game": _game(), "gen": WorldSpec.GEN, "name": nm, "seed": sd, "spec": WorldSpec.clean(sp)}, "  ")

## The world as one packed line ("DHW1:" + zlib + base64): small enough to paste into a message.
static func pack_text(nm: String, sd: int, sp: Dictionary) -> String:
	var raw := JSON.stringify({"format": FORMAT, "v": VERSION, "game": _game(), "gen": WorldSpec.GEN, "name": nm, "seed": sd, "spec": WorldSpec.clean(sp)}).to_utf8_buffer()
	return PREFIX + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE)) + ":" + str(raw.size())

## Read a world from file text or a packed line: {"ok": true, "name", "seed", "spec", "gen", "game"} or {"ok": false, "why"}.
static func unpack(text: String) -> Dictionary:
	text = text.strip_edges()
	if text == "":
		return _no("There is nothing to read.")
	if text.length() > MAX_TEXT:
		return _no("That is too big to be a world.")
	if text.begins_with(PREFIX):
		var rest := text.substr(PREFIX.length())
		var cut := rest.rfind(":")
		if cut <= 0:
			return _no("That line is cut short.")
		var size := int(rest.substr(cut + 1))
		var packed := Marshalls.base64_to_raw(rest.substr(0, cut).strip_edges())
		if packed.is_empty() or size <= 0 or size > MAX_TEXT:
			return _no("That line is not a packed world.")
		var raw := packed.decompress(size, FileAccess.COMPRESSION_DEFLATE)
		if raw.size() != size:
			return _no("That line is damaged (it did not unpack).")
		text = raw.get_string_from_utf8()
	var v = JSON.parse_string(text)
	if not v is Dictionary:
		return _no("That is not a Dicehollow world.")
	# (A world file from the library, saved without the wrapper, is read as version 1.)
	var fmt := str(v.get("format", ""))
	if fmt != "" and fmt != FORMAT:
		return _no("That is not a Dicehollow world.")
	var ver := int(v.get("v", 1))
	if ver < 1 or ver > VERSION:
		return _no("That world was saved by a newer Dicehollow (file version %d; this one reads up to %d). Update the game to open it." % [ver, VERSION])
	if int(v.get("gen", 0)) > WorldSpec.GEN:
		return _no("That world needs a newer world builder (%d; this game has %d). Update the game to open it." % [int(v.get("gen", 0)), WorldSpec.GEN])
	if not v.get("spec", null) is Dictionary or (v.spec as Dictionary).is_empty():
		return _no("That world has no map in it.")
	var spec := WorldSpec.clean(v.spec)
	if spec.is_empty():
		return _no("That world's map can't be read.")
	return {"ok": true, "name": clean_name(str(v.get("name", ""))), "seed": int(v.get("seed", 0)), "spec": spec, "gen": int(v.get("gen", 0)), "game": str(v.get("game", ""))}

## Import: read `text`, then save it in the library under a free name (its own, or `want`). {"ok", "name", "world"} or {"ok": false, "why"}.
static func import_text(text: String, want := "") -> Dictionary:
	var w := unpack(text)
	if not w.ok:
		return w
	var base := clean_name(want if want.strip_edges() != "" else str(w.name))
	if base == "":
		base = "Shared world %d" % int(w.seed)
	var nm := free_name(base)
	if not WorldSpec.save_world(nm, int(w.seed), w.spec):
		return _no("Couldn't save the world.")
	w.name = nm
	return {"ok": true, "name": nm, "world": WorldSpec.load_world(nm)}

static func import_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _no("That file is not there.")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return _no("Couldn't open that file.")
	if f.get_length() > MAX_TEXT:
		return _no("That is too big to be a world.")
	var text := f.get_as_text()
	f.close()
	var want := path.get_file().get_basename()
	var w := unpack(text)
	return import_text(text, str(w.get("name", "")) if w.ok and str(w.get("name", "")) != "" else want)

## Write world `w` ({"name", "seed", "spec"}) to `path`; "" when done, else why not.
static func export_file(w: Dictionary, path: String) -> String:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Couldn't write there."
	f.store_string(pack(str(w.get("name", "")), int(w.get("seed", 0)), w.get("spec", {})))
	f.close()
	return ""

static func clean_name(nm: String) -> String:
	nm = nm.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		nm = nm.replace(ch, "")
	return nm.left(40).strip_edges()

## "Name", or "Name 2", "Name 3"... the first no saved world has.
static func free_name(base: String) -> String:
	var have := {}
	for w in WorldSpec.list_worlds():
		have[str(w.name)] = true
	if not have.has(base):
		return base
	var i := 2
	while have.has("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]

static func _no(why: String) -> Dictionary:
	return {"ok": false, "why": why}

static func _game() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "dev"))

# ================================================================ the live world reaching the players

## The spec as players get it: everything but the DM's square-level detail.
static func for_players(sp: Dictionary) -> Dictionary:
	if not sp.has("detail"):
		return sp
	var out := sp.duplicate(false)
	out.erase("detail")
	return out

## A fingerprint of each top-level part of spec `sp`.
static func keys(sp: Dictionary) -> Dictionary:
	var out := {}
	for k in sp:
		out[str(k)] = hash(var_to_bytes(sp[k]))
	return out

## What a peer that holds the parts fingerprinted `have` needs to hold spec `sp`: {"set": {key: part}, "drop": [key], "keys": keys(sp)}.
static func delta(sp: Dictionary, have: Dictionary) -> Dictionary:
	var now := keys(sp)
	var set := {}
	for k in now:
		if not have.has(k) or int(have[k]) != int(now[k]):
			set[k] = sp[k]
	var drop: Array = []
	for k in have:
		if not now.has(k):
			drop.append(k)
	return {"set": set, "drop": drop, "keys": now}

## The spec held after taking delta `d`.
static func merge(held: Dictionary, d: Dictionary) -> Dictionary:
	var out := held.duplicate(false)
	for k in d.get("drop", []):
		out.erase(k)
	var set = d.get("set", {})
	if set is Dictionary:
		for k in set:
			out[k] = set[k]
	return out

## How many bytes a delta costs on the wire (for tests and the status line).
static func cost(d: Dictionary) -> int:
	return var_to_bytes(d).size()

# ================================================================ live edits (the painter in play)

## The spec a live edit leaves: `incoming` (cleaned) over `current`, with the world's shape and start kept as they are.
## The DM's square-level detail is kept unless `take_detail` (the host's own painter).
static func live_merge(current: Dictionary, incoming: Dictionary, take_detail: bool) -> Dictionary:
	if incoming.is_empty():
		return {}
	var out := WorldSpec.clean(incoming)
	if out.is_empty():
		return {}
	for k in LOCKED:
		if current.has(k):
			out[k] = current[k]
		else:
			out.erase(k)
	if not take_detail:
		if current.has("detail"):
			out.detail = current.detail
		else:
			out.erase("detail")
	return out
