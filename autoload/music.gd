extends Node
## Music and ambience (polish chat 5), composed in code like the sound effects: no audio files. Each mood is a
## seamless loop written note by note into a buffer that wraps round (plucked strings, soft pads, a flute, bells,
## bass and drums), built on a worker thread the first time it is wanted, then cached. Ambient beds (wind, birds,
## crickets, cave drips) are made the same way. Music crossfades when the mood changes: a fight starts the battle
## track, walking into a town the town tune.
##
##   Music.set_mood("battle")       # title, town, wilds, fey, dungeon, battle ("" = silence)
##   Music.set_ambience("birds")    # birds, night, wind, cave ("" = none)
##   Music.follow(state)            # pick both from a game state (battle.gd calls it on every change)
##
## Volume and mute are the player's own (user://settings.cfg [audio] music_volume / music_muted); ambience plays at
## the music volume. Music starts on, quieter than the effects.

signal settings_changed

const RATE := 22050
const BUS := "Music"
const AMB_BUS := "Ambience"
const SETTINGS := "user://settings.cfg"
const FADE := 2.0
const MOODS := ["title", "town", "wilds", "fey", "dungeon", "battle"]
const AMBIENCES := ["birds", "night", "wind", "cave"]
## How loud music sits under the sound effects at the same slider position.
const MUSIC_GAIN := 0.55
const AMB_GAIN := 0.5
const TABLE := 2048

var volume := 0.6
var muted := false
var mood := ""
var ambience := ""
## Set false to keep tests (and headless runs) from building any audio on their own.
var auto_build := true

var _cache := {}
var _building := {}
var _tasks := {}       # loop name -> the WorkerThreadPool task building it
var _stop := false     # the game is closing: loops still being built give up
var _players: Array[AudioStreamPlayer] = []
var _amb_players: Array[AudioStreamPlayer] = []
var _cur := 0
var _amb_cur := 0
var _pending_battle_end := 0.0
var _sine := PackedFloat32Array()
var _saw := PackedFloat32Array()
var _tri := PackedFloat32Array()
var _mutex := Mutex.new()

func _ready() -> void:
	_tables()
	auto_build = DisplayServer.get_name() != "headless"
	for b in [BUS, AMB_BUS]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	# Room for the instruments to ring in: a reverb on the music bus, a lighter one on the ambience.
	var mi := AudioServer.get_bus_index(BUS)
	if AudioServer.get_bus_effect_count(mi) == 0:
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.72
		rv.damping = 0.45
		rv.wet = 0.28
		rv.dry = 0.85
		rv.spread = 0.8
		AudioServer.add_bus_effect(mi, rv)
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -1.0
		AudioServer.add_bus_effect(mi, lim)
	var ai := AudioServer.get_bus_index(AMB_BUS)
	if AudioServer.get_bus_effect_count(ai) == 0:
		var rv2 := AudioEffectReverb.new()
		rv2.room_size = 0.5
		rv2.wet = 0.18
		rv2.dry = 0.9
		AudioServer.add_bus_effect(ai, rv2)
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)
		var q := AudioStreamPlayer.new()
		q.bus = AMB_BUS
		q.volume_db = -80.0
		add_child(q)
		_amb_players.append(q)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		volume = clampf(float(cfg.get_value("audio", "music_volume", volume)), 0.0, 1.0)
		muted = bool(cfg.get_value("audio", "music_muted", muted))
	_apply()

func _process(delta: float) -> void:
	if _pending_battle_end > 0.0:
		_pending_battle_end -= delta
		if _pending_battle_end <= 0.0 and mood == "battle":
			set_mood(_after_battle)

# ================================================================ public API

func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	_apply()
	_save()

func set_muted(m: bool) -> void:
	muted = m
	_apply()
	_save()

func toggle_muted() -> void:
	set_muted(not muted)

## Play a mood's loop, crossfading from whatever plays now. Builds it in the background if it isn't ready yet
## (the old music keeps playing until it is).
func set_mood(m: String) -> void:
	_pending_battle_end = 0.0
	if m == mood:
		return
	mood = m
	if m == "":
		_fade_to(_players, null, false)
		return
	if _cache.has(m):
		_fade_to(_players, _cache[m], false)
	elif auto_build:
		_build_async(m)

func set_ambience(a: String) -> void:
	if a == ambience:
		return
	ambience = a
	if a == "":
		_fade_to(_amb_players, null, true)
		return
	if _cache.has("amb_" + a):
		_fade_to(_amb_players, _cache["amb_" + a], true)
	elif auto_build:
		_build_async("amb_" + a)

var _after_battle := ""

## Follow a game state: the battle track in a fight (staying on it a moment after the last enemy falls), the place's
## music otherwise, and the place's ambience (crickets at night outdoors).
func follow(st: Dictionary) -> void:
	var want := mood_for(st)
	var amb := ambience_for(st, want)
	if mood == "battle" and want != "battle":
		# Let the fight's music ring out over the victory fanfare before the place's tune returns.
		if _pending_battle_end <= 0.0 or _after_battle != want:
			_after_battle = want
			_pending_battle_end = 3.0
	elif want != mood:
		set_mood(want)
	set_ambience(amb)

## The mood for a game state: battle in a fight; under the earth or in a dungeon, dungeon; in a town, town; in the
## Feywild, fey; anywhere else outdoors, wilds.
static func mood_for(st: Dictionary) -> String:
	if st.is_empty() or not st.has("cells"):
		return "title"
	if bool(st.get("in_combat", false)):
		return "battle"
	var strm = st.get("stream", null)
	if strm is Dictionary and not strm.is_empty():
		var realm := Realms.realm_of(strm)
		if Realms.is_under(realm):
			return "dungeon"
		if realm == "feywild":
			return "fey"
		var p := _party_cell(st)
		if p.x > -9999:
			var wp := Vector2(p.x + int(strm.get("ox", 0)), p.y + int(strm.get("oy", 0)))
			var t := Adventure.chunk_terrain(strm, Adventure._chunk_of(wp))
			if t == "town":
				return "town"
			if t in ["cave", "underdark", "dungeon"]:
				return "dungeon"
		return "wilds"
	match str(st.get("theme", "stone")):
		"stone", "cave", "dwarfhold":
			return "dungeon"
		"village", "tavern":
			return "town"
	return "wilds"

## The ambience under a mood: cave drips underground, wind on snow and badlands, crickets at night, birds by day.
static func ambience_for(st: Dictionary, m: String) -> String:
	if m == "title" or st.is_empty():
		return "wind"
	if m == "dungeon":
		return "cave"
	if str(st.get("theme", "")) in ["snow", "badlands"]:
		return "wind"
	if st.get("stream", null) is Dictionary and not st.stream.is_empty() and st.has("cal"):
		var h := GameCalendar.hour(st)
		if h < 6 or h >= 20:
			return "night"
	return "birds"

static func _party_cell(st: Dictionary) -> Vector2i:
	for c in st.get("combatants", {}).values():
		if str(c.get("kind", "")) == "pc" and not bool(c.get("dead", false)) and c.get("pos", null) is Vector2i:
			return c.pos
	return Vector2i(-99999, -99999)

## Build a loop now, on this thread, and return its samples (tests; art_test checks every mood).
func render(name: String) -> PackedFloat32Array:
	return _render(name)

func is_ready(name: String) -> bool:
	return _cache.has(name)

# ================================================================ playing

func _apply() -> void:
	var on := not muted and volume > 0.0
	var mi := AudioServer.get_bus_index(BUS)
	var ai := AudioServer.get_bus_index(AMB_BUS)
	AudioServer.set_bus_mute(mi, not on)
	AudioServer.set_bus_mute(ai, not on)
	if on:
		AudioServer.set_bus_volume_db(mi, linear_to_db(volume * MUSIC_GAIN))
		AudioServer.set_bus_volume_db(ai, linear_to_db(volume * AMB_GAIN))
	settings_changed.emit()

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("audio", "music_volume", volume)
	cfg.set_value("audio", "music_muted", muted)
	cfg.save(SETTINGS)

func _fade_to(pl: Array[AudioStreamPlayer], stream: AudioStream, amb: bool) -> void:
	var cur := _amb_cur if amb else _cur
	var old := pl[cur]
	var nxt := pl[1 - cur]
	if stream != null and old.stream == stream and old.playing:
		return
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -60.0, FADE)
		tw.tween_callback(old.stop)
	if stream != null:
		nxt.stream = stream
		nxt.volume_db = -50.0
		nxt.play()
		create_tween().tween_property(nxt, "volume_db", 0.0, FADE).set_trans(Tween.TRANS_SINE)
		if amb:
			_amb_cur = 1 - cur
		else:
			_cur = 1 - cur

func _build_async(name: String) -> void:
	if _building.has(name) or _stop:
		return
	_building[name] = true
	_tasks[name] = WorkerThreadPool.add_task(func():
		var buf := _render(name)
		if _stop:
			return
		var wav := _to_wav(buf)
		call_deferred("_built", name, wav))

## The game is closing. A loop still being built on another thread must end first: left running, it carried on
## using this node after it was freed, and the game crashed as it quit.
func _exit_tree() -> void:
	_stop = true
	for id in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()

func _built(name: String, wav: AudioStreamWAV) -> void:
	_building.erase(name)
	if _tasks.has(name):
		WorkerThreadPool.wait_for_task_completion(_tasks[name])
		_tasks.erase(name)
	_cache[name] = wav
	if name == mood:
		_fade_to(_players, wav, false)
	elif name == "amb_" + ambience:
		_fade_to(_amb_players, wav, true)

func _to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.0001
	for v in buf:
		peak = maxf(peak, absf(v))
	var g := 0.9 / peak
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = buf.size()
	return w

# ================================================================ instruments

func _tables() -> void:
	_sine.resize(TABLE)
	_saw.resize(TABLE)
	_tri.resize(TABLE)
	for i in TABLE:
		var ph := float(i) / TABLE * TAU
		_sine[i] = sin(ph)
		# A soft saw: the first six harmonics, falling off.
		var s := 0.0
		for h in range(1, 7):
			s += sin(ph * h) / (h * 1.15)
		_saw[i] = s * 0.6
		var t := float(i) / TABLE
		_tri[i] = 4.0 * absf(t - 0.5) - 1.0

static func _mf(m: float) -> float:
	return 440.0 * pow(2.0, (m - 69.0) / 12.0)

## Add `src` into the looping buffer at sample `at` (wrapping round the end).
static func _add(buf: PackedFloat32Array, at: int, src: PackedFloat32Array, gain: float) -> void:
	var n := buf.size()
	var j := posmod(at, n)
	for i in src.size():
		buf[j] += src[i] * gain
		j += 1
		if j >= n:
			j = 0

static func _env(i: int, n: int, att: int, rel: int) -> float:
	var e := 1.0
	if i < att:
		e = float(i) / att
	if i > n - rel:
		e = minf(e, float(n - i) / rel)
	return e

## A plucked string (Karplus-Strong): lute, harp, a low ostinato.
func _pluck(f: float, sec: float, bright := 0.5, decay := 0.996, rng: RandomNumberGenerator = null) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var L := maxi(2, int(RATE / f))
	var ring := PackedFloat32Array()
	ring.resize(L)
	var lp := 0.0
	for i in L:
		var x := (rng.randf() if rng else randf()) * 2.0 - 1.0
		lp += bright * (x - lp)
		ring[i] = lp
	var k := 0
	for i in n:
		var a := ring[k]
		var b := ring[(k + 1) % L]
		ring[k] = (a + b) * 0.5 * decay
		out[i] = a * _env(i, n, 8, mini(n / 4, 600))
		k = (k + 1) % L
	return out

## A table oscillator with an attack/release envelope, optional vibrato and a one-pole low-pass.
func _osc(table: PackedFloat32Array, f: float, sec: float, att: float, rel: float, vib := 0.0, cutoff := 1.0, detune := 0.0) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var ph2 := 0.37
	var inc := f * TABLE / RATE
	var inc2 := f * (1.0 + detune) * TABLE / RATE
	var lp := 0.0
	var a := int(att * RATE)
	var r := int(rel * RATE)
	for i in n:
		var v := 1.0
		if vib > 0.0 and i > RATE / 5:
			v = 1.0 + vib * sin(TAU * 5.2 * i / RATE)
		ph = fmod(ph + inc * v, TABLE)
		var s := table[int(ph)]
		if detune != 0.0:
			ph2 = fmod(ph2 + inc2 * v, TABLE)
			s = (s + table[int(ph2)]) * 0.5
		lp += cutoff * (s - lp)
		out[i] = lp * _env(i, n, a, r)
	return out

## A bell: inharmonic partials, each fading at its own rate.
func _bell(f: float, sec: float) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var parts := [[1.0, 1.0, 2.2], [2.0, 0.45, 3.5], [2.76, 0.35, 4.5], [5.4, 0.15, 7.0]]
	for p in parts:
		var inc: float = f * float(p[0]) * TABLE / RATE
		var ph := 0.0
		for i in n:
			ph = fmod(ph + inc, TABLE)
			out[i] += _sine[int(ph)] * float(p[1]) * exp(-float(p[2]) * i / RATE) * minf(1.0, i / 40.0)
	return out

## A flute or recorder: sine with a little second harmonic, vibrato and breath.
func _flute(f: float, sec: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := _osc(_sine, f, sec, 0.06, minf(0.15, sec * 0.3), 0.006)
	var o2 := _osc(_sine, f * 2.0, sec, 0.08, minf(0.15, sec * 0.3), 0.006)
	var br := 0.0
	for i in n:
		br += 0.08 * ((rng.randf() * 2.0 - 1.0) - br)
		out[i] = out[i] * 0.85 + o2[i] * 0.12 + br * 0.05 * _env(i, n, 400, 600)
	return out

func _kick(sec := 0.35) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 45.0 + 80.0 * exp(-t * 28.0)
		ph += f * TABLE / RATE
		out[i] = _sine[int(fmod(ph, TABLE))] * exp(-t * 9.0)
	return out

## A big frame drum / taiko: a low thump with a skin of noise.
func _drum(f: float, sec: float, noise: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += (f * (1.0 + 0.6 * exp(-t * 30.0))) * TABLE / RATE
		lp += 0.25 * ((rng.randf() * 2.0 - 1.0) - lp)
		out[i] = (_sine[int(fmod(ph, TABLE))] * 0.9 + lp * noise) * exp(-t * 7.0)
	return out

## A shaker or tambourine tick: high, short noise.
func _shaker(sec: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var prev := 0.0
	for i in n:
		var x := rng.randf() * 2.0 - 1.0
		out[i] = (x - prev) * exp(-float(i) / RATE * 40.0) * 0.5
		prev = x
	return out

# ================================================================ composing

## Scale degree -> MIDI note (degrees past 7 go up an octave).
static func _deg(root: int, scale: Array, d: int) -> int:
	var o := floori(d / 7.0)
	return root + int(scale[posmod(d, 7)]) + 12 * o

static func _chord(root: int, scale: Array, d: int) -> Array:
	return [_deg(root, scale, d), _deg(root, scale, d + 2), _deg(root, scale, d + 4)]

## A melody over a progression: chord tones on strong beats, steps between, phrases A A' B A.
static func _melody(rng: RandomNumberGenerator, root: int, scale: Array, prog: Array, beats: int, rhythms: Array) -> Array:
	var phrases := {}
	var out := []   # [bar, beat offset, length beats, midi]
	var cur := 9
	for b in prog.size():
		var key: String = ["A", "A", "B", "A"][(b / 2) % 4]
		var half := b % 2
		var pk: String = key + str(half)
		var notes: Array
		if phrases.has(pk) and not (key == "A" and (b / 2) % 4 == 1 and half == 1):
			notes = phrases[pk]
		else:
			notes = []
			var rh: Array = rhythms[rng.randi() % rhythms.size()]
			var t := 0.0
			for ln in rh:
				var strong := fmod(t, 2.0) == 0.0
				if strong:
					# Nearest chord tone (degrees relative to the chord's root) to where the tune is.
					var best := cur
					var bd := 99
					for ct in [0, 2, 4, 7, 9]:
						for oc in [-7, 0, 7]:
							var dd: int = int(prog[b]) + ct + oc
							if absi(dd - cur) < bd and dd >= 4 and dd <= 16:
								bd = absi(dd - cur)
								best = dd
					cur = best
				else:
					cur = clampi(cur + [-2, -1, -1, 1, 1, 2][rng.randi() % 6], 4, 16)
				notes.append([t, float(ln), cur])
				t += float(ln)
			phrases[pk] = notes
		for nt in notes:
			out.append([b, nt[0], nt[1], _deg(root, scale, int(nt[2]))])
	return out

func _render(name: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	match name:
		"title": return _song(rng, 76, 4, 50, [0, 2, 4, 5, 7, 9, 11], [0, 4, 5, 3, 0, 4, 3, 4, 5, 3, 0, 4, 5, 3, 4, 0], "title")
		"town": return _song(rng, 100, 3, 55, [0, 2, 4, 5, 7, 9, 11], [0, 3, 4, 0, 5, 1, 4, 0, 0, 3, 4, 0, 5, 3, 4, 0], "town")
		"wilds": return _song(rng, 66, 4, 52, [0, 2, 3, 5, 7, 9, 10], [0, 3, 0, 6, 0, 3, 5, 4, 0, 3, 0, 6, 5, 3, 4, 0], "wilds")
		"fey": return _song(rng, 84, 3, 57, [0, 2, 4, 6, 7, 9, 11], [0, 1, 0, 4, 5, 1, 2, 4, 0, 1, 0, 4, 5, 2, 4, 0], "fey")
		"dungeon": return _song(rng, 54, 4, 50, [0, 1, 3, 5, 7, 8, 10], [0, 0, 5, 0, 6, 0, 1, 0, 0, 5, 6, 0], "dungeon")
		"battle": return _song(rng, 132, 4, 45, [0, 2, 3, 5, 7, 8, 10], [0, 5, 6, 0, 0, 5, 3, 4, 0, 5, 6, 0, 3, 5, 4, 4], "battle")
		"amb_birds": return _amb_birds(rng)
		"amb_night": return _amb_night(rng)
		"amb_wind": return _amb_wind(rng, 1.0)
		"amb_cave": return _amb_cave(rng)
	return PackedFloat32Array()

## One looping piece: bpm, beats a bar, root MIDI note, scale, chord degree per bar, and the arrangement by style.
func _song(rng: RandomNumberGenerator, bpm: int, beats: int, root: int, scale: Array, prog: Array, style: String) -> PackedFloat32Array:
	var beat := 60.0 / bpm
	var bar := beat * beats
	var n := int(bar * prog.size() * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var at := func(b: int, off: float) -> int:
		return int((b * bar + off * beat) * RATE)
	var bars := prog.size()
	for b in bars:
		if _stop:
			return buf
		var d: int = prog[b]
		var ch := _chord(root, scale, d)
		match style:
			"title", "fey":
				# Pad under each bar, harp arpeggio rising and falling, a soft drum on the one.
				for m in ch:
					_add(buf, at.call(b, 0), _osc(_saw, _mf(m), bar + 0.4, 0.5, 0.6, 0.0, 0.05, 0.004), 0.09)
				var arp := [ch[0] + 12, ch[1] + 12, ch[2] + 12, ch[1] + 24, ch[2] + 12, ch[1] + 12]
				var steps := beats * 2
				for s in steps:
					var m2: int = arp[s % arp.size()]
					_add(buf, at.call(b, s * 0.5), _pluck(_mf(m2), 1.4, 0.55, 0.997, rng), 0.22 if style == "title" else 0.18)
					if style == "fey" and s % 3 == 0:
						_add(buf, at.call(b, s * 0.5), _bell(_mf(m2 + 24), 1.6), 0.05)
				_add(buf, at.call(b, 0), _osc(_tri, _mf(ch[0] - 12), bar * 0.9, 0.02, 0.4), 0.16)
				if style == "title":
					_add(buf, at.call(b, 0), _drum(70.0, 0.6, 0.2, rng), 0.25)
			"town":
				# A waltz: bass on one, lute chords on two and three, a tambourine, the tune on a recorder.
				_add(buf, at.call(b, 0), _pluck(_mf(ch[0] - 12), 1.0, 0.35, 0.995, rng), 0.42)
				for s in [1, 2]:
					for m in ch:
						_add(buf, at.call(b, s) + rng.randi_range(0, 160), _pluck(_mf(m + 12), 0.7, 0.6, 0.994, rng), 0.12)
				for s in 3:
					_add(buf, at.call(b, s), _shaker(0.12, rng), 0.12 if s == 0 else 0.07)
			"wilds":
				# Open fifths drifting under a slow pad, a harp note now and then, wind-like and wide.
				for m in [ch[0], ch[0] + 7, ch[1] + 12]:
					_add(buf, at.call(b, 0), _osc(_saw, _mf(m), bar + 0.8, 1.2, 1.2, 0.003, 0.035, 0.005), 0.08)
				_add(buf, at.call(b, 0), _osc(_tri, _mf(ch[0] - 12), bar + 0.5, 0.6, 0.8), 0.13)
				for s in [0, 1.5, 2.5]:
					if rng.randf() < 0.7:
						_add(buf, at.call(b, s), _pluck(_mf(ch[rng.randi() % 3] + 12), 2.0, 0.45, 0.998, rng), 0.16)
			"dungeon":
				# A low drone, a slow heartbeat, bells that hang in the dark, an uneasy semitone now and then.
				_add(buf, at.call(b, 0), _osc(_saw, _mf(root - 12), bar + 0.6, 1.0, 1.0, 0.0, 0.03, 0.006), 0.13)
				_add(buf, at.call(b, 0), _osc(_saw, _mf(root - 5), bar + 0.6, 1.5, 1.0, 0.0, 0.025, 0.004), 0.07)
				for s in [0, 0.6]:
					_add(buf, at.call(b, s), _drum(52.0, 0.8, 0.05, rng), 0.3 if s == 0 else 0.18)
				if rng.randf() < 0.75:
					_add(buf, at.call(b, float(rng.randi_range(0, 3)) + 0.5), _bell(_mf(ch[rng.randi() % 3] + 12), 3.5), 0.12)
				if b % 4 == 3:
					_add(buf, at.call(b, 2), _osc(_sine, _mf(root + 1 + 12), 2.5, 0.8, 1.2, 0.004), 0.05)
			"battle":
				# Driving low strings in eighths, taiko on the beat with fills, brass stabs on chord changes.
				for s in beats * 2:
					var m3: int = ch[0] - 12 if s % 4 != 3 else ch[2] - 12
					_add(buf, at.call(b, s * 0.5), _pluck(_mf(m3), 0.4, 0.5, 0.99, rng), 0.3)
				for s in beats:
					_add(buf, at.call(b, s), _drum(60.0 if s % 2 == 0 else 85.0, 0.5, 0.35, rng), 0.42 if s % 2 == 0 else 0.3)
				if b % 4 == 3:
					for s in 4:
						_add(buf, at.call(b, 2 + s * 0.5), _drum(95.0, 0.3, 0.45, rng), 0.25)
				if b == 0 or prog[b] != prog[b - 1]:
					for m in ch:
						_add(buf, at.call(b, 0), _osc(_saw, _mf(m), beat * 1.5, 0.03, 0.3, 0.0, 0.12, 0.006), 0.13)
				for m in ch:
					_add(buf, at.call(b, 0), _osc(_saw, _mf(m + 12), bar, 0.3, 0.3, 0.004, 0.04, 0.003), 0.05)
				_add(buf, at.call(b, 0), _kick(), 0.35)
	# The tune: in the second half of the loop (the first half is the accompaniment alone).
	var rhythms := {"title": [[2, 1, 1], [1, 1, 2], [3, 1], [1, 1, 1, 1]], "town": [[1, 1, 1], [2, 1], [1, 2]], "wilds": [[3, 1], [4], [2, 2]],
		"fey": [[1, 1, 1], [2, 1], [3]], "dungeon": [[4], [3, 1]], "battle": [[1, 1, 2], [2, 1, 1], [1, 1, 1, 1], [0.5, 0.5, 1, 2]]}
	var mel := _melody(rng, root + 12, scale, prog, beats, rhythms.get(style, [[4]]))
	for nt in mel:
		var b2: int = nt[0]
		if b2 < bars / 2:
			continue
		var ln: float = float(nt[2]) * beat
		var f := _mf(float(nt[3]))
		match style:
			"battle":
				_add(buf, at.call(b2, nt[1]), _osc(_saw, f, ln * 0.95, 0.03, 0.08, 0.004, 0.18, 0.004), 0.12)
			"dungeon":
				if rng.randf() < 0.5:
					_add(buf, at.call(b2, nt[1]), _flute(f * 0.5, ln, rng), 0.12)
			_:
				_add(buf, at.call(b2, nt[1]), _flute(f, ln * 0.95, rng), 0.2)
	return buf

# ---------------------------------------------------------------- ambience

func _amb_wind(rng: RandomNumberGenerator, gain: float, sec := 24.0) -> PackedFloat32Array:
	var n := int(sec * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		if _stop and (i & 4095) == 0:
			return out
		var t := float(i) / n
		# Two slow swells that complete whole cycles in the loop, so it wraps without a seam.
		var sw := 0.55 + 0.3 * sin(TAU * t * 2.0) + 0.15 * sin(TAU * t * 5.0 + 1.0)
		lp += 0.02 * ((rng.randf() * 2.0 - 1.0) - lp)
		lp2 += (0.03 + 0.04 * sw) * (lp - lp2)
		out[i] = lp2 * sw * 6.0 * gain
	# Cross-fade the last half second into the start.
	var x := int(0.5 * RATE)
	for i in x:
		var k := float(i) / x
		out[i] = out[i] * k + out[n - x + i] * (1.0 - k)
	out.resize(n - x)
	return out

func _amb_birds(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var buf := _amb_wind(rng, 0.35)
	var n := buf.size()
	var t := 0.4
	while t < float(n) / RATE - 0.2:
		# A bird: a short series of chirps sweeping down or up.
		var base := rng.randf_range(2200.0, 4200.0)
		var count := rng.randi_range(2, 6)
		var up := rng.randf() < 0.4
		for k in count:
			var len := rng.randf_range(0.05, 0.11)
			var m := int(len * RATE)
			var ch := PackedFloat32Array()
			ch.resize(m)
			var ph := 0.0
			for i in m:
				var u := float(i) / m
				var f := base * (1.0 + (0.35 * u if up else 0.35 * (1.0 - u)))
				ph += f * TABLE / RATE
				ch[i] = _sine[int(fmod(ph, TABLE))] * sin(PI * u)
			_add(buf, int((t + k * (len + 0.04)) * RATE), ch, rng.randf_range(0.05, 0.12))
		t += rng.randf_range(0.8, 3.0)
	return buf

func _amb_night(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var buf := _amb_wind(rng, 0.25)
	var n := buf.size()
	# Crickets: chirps of a fast-pulsed high tone, two or three voices at their own pace.
	for v in 3:
		var f := rng.randf_range(4200.0, 5200.0)
		var t := rng.randf_range(0.0, 0.5)
		var gap := rng.randf_range(0.6, 1.1)
		while t < float(n) / RATE:
			var m := int(0.16 * RATE)
			var ch := PackedFloat32Array()
			ch.resize(m)
			var ph := 0.0
			for i in m:
				var u := float(i) / RATE
				ph += f * TABLE / RATE
				var am := maxf(0.0, sin(TAU * 32.0 * u))
				ch[i] = _sine[int(fmod(ph, TABLE))] * am * sin(PI * float(i) / m)
			_add(buf, int(t * RATE), ch, 0.04)
			t += gap * rng.randf_range(0.85, 1.15)
	return buf

func _amb_cave(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var buf := _amb_wind(rng, 0.2)
	var n := buf.size()
	var t := 0.3
	while t < float(n) / RATE:
		# A drip: a short falling plink.
		var f := rng.randf_range(900.0, 1900.0)
		var m := int(0.18 * RATE)
		var ch := PackedFloat32Array()
		ch.resize(m)
		var ph := 0.0
		for i in m:
			var u := float(i) / RATE
			ph += f * (1.0 + 1.2 * exp(-u * 40.0)) * TABLE / RATE
			ch[i] = _sine[int(fmod(ph, TABLE))] * exp(-u * 26.0)
		_add(buf, int(t * RATE), ch, rng.randf_range(0.05, 0.12))
		t += rng.randf_range(0.7, 3.2)
	return buf
