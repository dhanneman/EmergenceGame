extends Node
## Autoload "Audio": sound effects, layered music and haptics.
##
## Sounds are loaded by name from res://assets/audio/<name>.wav, so replacing a
## file with a real recording of the same name needs no code change.
## Music is four loops of the same length that always play in sync; their
## volumes fade in and out with Suspicion and the Kill Switch.
## Settings (sound, music, haptics) are saved in the Profile.

const SFX_VOICES := 10
const MUSIC_LAYERS := ["music_calm", "music_tense", "music_urgent", "heartbeat"]
const SILENT_DB := -60.0
const FADE_DB_PER_SEC := 25.0
## How each moment feels in the hand: [duration ms, amplitude 0..1].
const HAPTICS := {
	"light": [15, 0.35], "medium": [35, 0.6], "heavy": [90, 1.0],
}
## Minimum seconds between two plays of the same sound, so fast-forward
## doesn't turn into noise.
const THROTTLE := {"spread": 0.35, "audit_hit": 0.3, "auditor": 0.25, "click": 0.03}

var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _last_played := {}
var _music: Array[AudioStreamPlayer] = []
var _music_target := [-10.0, SILENT_DB, SILENT_DB, SILENT_DB]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_bus("SFX")
	_make_bus("Music")
	for i in SFX_VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_voices.append(p)
	for name in MUSIC_LAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.stream = _stream(name, true)
		p.volume_db = SILENT_DB
		add_child(p)
		_music.append(p)
	_music[0].volume_db = -10.0
	for p in _music:
		p.play()
	apply_settings()
	# Every button in the game clicks, including ones made in code later.
	get_tree().node_added.connect(func(n: Node):
		if n is BaseButton:
			n.pressed.connect(func(): play("click", -6.0)))


func _make_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


func _stream(name: String, loop := false) -> AudioStream:
	if _streams.has(name):
		return _streams[name]
	var path := "res://assets/audio/%s.wav" % name
	var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
	# Music loops are set in the .import files; this is a fallback for a
	# replacement file imported without looping.
	if s is AudioStreamWAV and loop and s.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(s.get_length() * s.mix_rate)
	_streams[name] = s
	return s


# ---------------------------------------------------------------- settings

func setting(key: String) -> bool:
	return Profile.data.get("settings", {}).get(key, true)


func set_setting(key: String, on: bool) -> void:
	if not Profile.data.has("settings"):
		Profile.data["settings"] = {}
	Profile.data["settings"][key] = on
	Profile.save_profile()
	apply_settings()


func apply_settings() -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), not setting("sound"))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not setting("music"))


# ---------------------------------------------------------------- effects

## Plays a sound effect by file name, with a little pitch variety.
func play(name: String, volume_db := 0.0, pitch_jitter := 0.04) -> void:
	volume_db -= 3.0   # headroom so overlapping sounds do not clip
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_played.get(name, -10.0)) < THROTTLE.get(name, 0.0):
		return
	_last_played[name] = now
	var s := _stream(name)
	if s == null:
		return
	var p := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()


## Vibrates the phone: "light", "medium", "heavy" or "double".
func haptic(kind: String) -> void:
	if not setting("haptics"):
		return
	if kind == "double":
		_buzz(HAPTICS["medium"])
		get_tree().create_timer(0.12).timeout.connect(func(): _buzz(HAPTICS["medium"]))
		return
	_buzz(HAPTICS.get(kind, HAPTICS["light"]))


func _buzz(h: Array) -> void:
	Input.vibrate_handheld(int(h[0]), float(h[1]))


# ---------------------------------------------------------------- music

## Called every frame by the game. stage 0..3, kill_switch -1..100.
func set_intensity(stage: int, kill_switch: float) -> void:
	_music_target = [
		-10.0,
		-11.0 if stage >= 1 else SILENT_DB,
		-12.0 if stage >= 2 else SILENT_DB,
		-6.0 if kill_switch >= 75.0 else SILENT_DB,
	]


## Back to just the calm pad (menu, end of run).
func calm() -> void:
	set_intensity(0, -1.0)


func _process(delta: float) -> void:
	for i in _music.size():
		_music[i].volume_db = move_toward(_music[i].volume_db, _music_target[i], FADE_DB_PER_SEC * delta)


func _exit_tree() -> void:
	for p in _music + _voices:
		p.stop()
		p.stream = null
	_streams.clear()
