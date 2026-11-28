class_name Sfx
extends Node3D
## Placeholder sounds, synthesised in code so the game needs no audio files. For now there is
## one: the dry, sudden boom of a chunk of earth torn out of the ground (a low thump, the snap of
## the ground giving way and a short crunch of earth), deeper, longer and louder for heavier
## chunks.
## Like Vfx, it only listens to the World's presentation events: removing this node changes
## nothing in the game.

const MIX_RATE := 22050
## Sounds that can play at once.
const VOICES := 6
## Chunks this heavy (kg) get the deepest boom. The chunks pulled today (10 to 170 kg) are at
## the light end: bigger rocks are still to come.
const HEAVY_MASS := 2000.0

var _light_boom: AudioStreamWAV
var _heavy_boom: AudioStreamWAV
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_light_boom = _make_boom(150.0, 55.0, 0.07, 0.05, 0.4)
	_heavy_boom = _make_boom(105.0, 36.0, 0.2, 0.16, 1.0)
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 8.0
		voice.max_distance = 80.0
		add_child(voice)
		_voices.append(voice)


func setup(world: World) -> void:
	world.effect_requested.connect(_on_effect)


func _on_effect(kind: StringName, at: Vector3, details: Dictionary) -> void:
	if kind == &"rock_extracted":
		var heft := clampf(sqrt(float(details.get("mass", 50.0)) / HEAVY_MASS), 0.0, 1.0)
		# The pitch scales both the pitch and the length: heavier is lower and longer.
		if heft < 0.5:
			_play(_light_boom, at, lerpf(-4.0, 0.0, heft * 2.0), lerpf(1.2, 0.85, heft * 2.0))
		else:
			_play(_heavy_boom, at, lerpf(0.0, 4.0, heft * 2.0 - 1.0), lerpf(1.1, 0.8, heft * 2.0 - 1.0))


func _play(stream: AudioStream, at: Vector3, volume_db: float, pitch: float) -> void:
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch * randf_range(0.95, 1.05)
	voice.global_position = at
	voice.play()


## A dry boom of `seconds`: a low thump whose pitch drops fast from `start_hz` to `end_hz` (a
## blow on packed earth, fading over `body_decay` s), a very short burst of bright noise (the
## ground snapping) and darker noise fading over `grit_decay` s (earth crumbling). No echo and
## no tail: that is what makes it dry.
static func _make_boom(start_hz: float, end_hz: float, body_decay: float, grit_decay: float, seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bright_k := 1.0 - exp(-TAU * 3200.0 / MIX_RATE)
	var dark_k := 1.0 - exp(-TAU * 380.0 / MIX_RATE)
	var phase := 0.0
	var bright := 0.0
	var dark := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(end_hz, start_hz, exp(-t / 0.03)) / MIX_RATE
		var body := (sin(phase) + 0.35 * sin(2.0 * phase)) * exp(-t / body_decay) * (1.0 - exp(-t / 0.0012))
		var noise := rng.randf_range(-1.0, 1.0)
		bright += (noise - bright) * bright_k
		dark += (noise - dark) * dark_k
		var crack := bright * exp(-t / 0.01)
		var grit := dark * exp(-t / grit_decay)
		var value := tanh(1.8 * (body + 1.2 * crack + 2.5 * grit))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var data := PackedByteArray()
	data.resize(count * 2)
	var fade := int(0.02 * MIX_RATE)
	for i in count:
		var value := samples[i] / peak * 0.9
		if i > count - fade:
			value *= float(count - i) / fade # No click at the end.
		data.encode_s16(i * 2, int(value * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
