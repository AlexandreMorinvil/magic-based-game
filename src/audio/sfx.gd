class_name Sfx
extends Node3D
## Placeholder sounds, synthesised in code so the game needs no audio files:
## - the dry, sudden boom of a chunk of earth torn out of the ground (a low thump, the snap of
##   the ground giving way and a short crunch of earth), deeper, longer and louder for heavier
##   chunks; a rock cut free of the ground gets a deeper one still;
## - the grinding rumble of rock straining against the ground while it is being cut free or a
##   heavy rock is being lifted, louder and higher as the effort builds;
## - splashes: a small plop and hiss for a chunk or a mass of water, a deep heavy one for a big
##   rock or a character falling in;
## - rocks knocking: a dull thud where a rock lands on the ground or on a rock lying on it, deep
##   with a rumble of the ground for heavy rocks and gravel scattering for hard knocks; a hard,
##   short clack of stone on stone where rocks meet (alone when they meet in the air), lower for
##   heavier rocks; gentle touches are quiet;
## - rock breaking: a sharp crack of stone splitting (a snap, the ring of the stone, a crunch of
##   grains giving way), deeper and louder for heavier rock, with the rattle of the pieces when it
##   shatters; earth crumbling for soil (a dull, gritty burst); a crunch where a blow dents a rock
##   or craters the ground;
## - a character's moves: a whoosh for a dash (higher for a jump in the air, lower
##   for the start of a slam), a boom where a slam lands, a thud for a hard landing.
## Like Vfx, it only listens to the World's presentation events: removing this node changes
## nothing in the game.

const MIX_RATE := 22050
## Sounds that can play at once.
const VOICES := 10
## Water sounds are played this much quieter (dB) than they were first tuned at: they were too loud.
const WATER_QUIETER_DB := 16.0
## Water sounds close together are each played this much quieter (dB) per water sound heard just
## before, down to WATER_CROWD_MAX_DB; that count fades over WATER_CROWD_FADE s.
const WATER_CROWD_DB := 3.0
const WATER_CROWD_MAX_DB := 10.0
const WATER_CROWD_FADE := 0.6

var _light_boom: AudioStreamWAV
var _heavy_boom: AudioStreamWAV
var _rumble: AudioStreamWAV
var _small_splash: AudioStreamWAV
var _big_splash: AudioStreamWAV
## How many water sounds were heard just now (each counts 1, fading over WATER_CROWD_FADE s): a
## pour or a fight with water sets off many in a row, and each one more is played quieter.
var _water_crowd := 0.0
var _whoosh: AudioStreamWAV
var _light_thud: AudioStreamWAV
var _heavy_thud: AudioStreamWAV
var _clack: AudioStreamWAV
var _crack: AudioStreamWAV
var _crumble: AudioStreamWAV
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _rumble_voice: AudioStreamPlayer3D
## The strain being heard: whose (an instance id), how heavy (0..1), how long it takes (s, 0
## once it has ended) and how long it has lasted.
var _strain_source := 0
var _strain_heft := 0.0
var _strain_duration := 0.0
var _strain_elapsed := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_light_boom = _make_boom(150.0, 55.0, 0.07, 0.05, 0.4)
	_heavy_boom = _make_boom(105.0, 36.0, 0.2, 0.16, 1.0)
	_rumble = _make_rumble(2.0)
	_small_splash = _make_splash(0.55, 520.0, 0.35, 3)
	_big_splash = _make_splash(1.1, 260.0, 1.0, 5)
	_whoosh = _make_whoosh(0.26)
	_light_thud = _make_thud(140.0, 62.0, 0.06, 0.12, 0.5, 0.45)
	_heavy_thud = _make_thud(85.0, 33.0, 0.22, 0.55, 1.0, 1.6)
	_clack = _make_clack(0.3)
	_crack = _make_crack(0.6)
	_crumble = _make_crumble(0.75)
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 8.0
		voice.max_distance = 80.0
		add_child(voice)
		_voices.append(voice)
	_rumble_voice = AudioStreamPlayer3D.new()
	_rumble_voice.stream = _rumble
	_rumble_voice.unit_size = 8.0
	_rumble_voice.max_distance = 60.0
	add_child(_rumble_voice)


func setup(world: World) -> void:
	world.effect_requested.connect(_on_effect)
	world.reset_performed.connect(_stop_rumble)


func _process(delta: float) -> void:
	_water_crowd *= exp(-delta / WATER_CROWD_FADE)
	if not _rumble_voice.playing:
		return
	if _strain_duration > 0.0:
		_strain_elapsed += delta
		var progress := clampf(_strain_elapsed / _strain_duration, 0.0, 1.0)
		_rumble_voice.volume_db = lerpf(-16.0, 0.0, progress) + 4.0 * _strain_heft
		_rumble_voice.pitch_scale = lerpf(0.75, 1.05, progress) * lerpf(1.25, 0.7, _strain_heft)
	else:
		_rumble_voice.volume_db -= 70.0 * delta # Fades out quickly once it has ended.
		if _rumble_voice.volume_db < -40.0:
			_rumble_voice.stop()


func _on_effect(kind: StringName, at: Vector3, details: Dictionary) -> void:
	match kind:
		&"dash":
			_play(_whoosh, at, -7.0, 0.85 if details.get("backstep", false) else 1.0)
		&"air_jump":
			_play(_whoosh, at, -11.0, 1.45)
		&"slam_started":
			_play(_whoosh, at, -5.0, 0.6)
		&"slam_landed":
			var power: float = details.get("power", 0.3)
			_play(_heavy_boom, at, lerpf(-3.0, 5.0, power), lerpf(1.05, 0.7, power))
		&"hard_landing":
			_play(_light_boom, at, -9.0, 0.8)
		&"water_splash", &"water_splat":
			var strength := clampf(float(details.get("mass", 20.0)) * float(details.get("speed", 3.0)) / 1500.0, 0.0, 1.0)
			if details.get("water_landed", false):
				strength = clampf(float(details.get("volume", 0.05)) * 3.0, 0.0, 1.0)
			elif kind == &"water_splat":
				# Water slapping a surface: louder for more of it, hitting harder.
				strength = clampf(float(details.get("volume", 0.05)) * 3.0 * clampf(float(details.get("speed", 6.0)) / 8.0, 0.3, 1.2), 0.0, 1.0)
			if strength < 0.35:
				_play_water(_small_splash, at, lerpf(-12.0, -2.0, strength / 0.35), lerpf(1.25, 0.95, strength / 0.35))
			else:
				_play_water(_big_splash, at, lerpf(-4.0, 3.0, (strength - 0.35) / 0.65), lerpf(1.1, 0.8, (strength - 0.35) / 0.65))
		&"water_clash":
			# Two masses of water slapping together: louder and deeper for more water meeting faster.
			var strength := clampf(float(details.get("volume", 0.2)) * 1.5 * clampf(float(details.get("speed", 4.0)) / 8.0, 0.25, 1.5), 0.0, 1.0)
			_play_water(_big_splash if strength >= 0.3 else _small_splash, at, lerpf(-8.0, 4.0, strength), lerpf(1.2, 0.75, strength))
		&"impact":
			if details.has("ground") and details.get("material", &"") != Surface.WATER:
				_knock(at, details)
		&"rock_broke":
			_break(at, details)
		&"character_crushed":
			_play(_heavy_boom, at, 3.0, 0.62)
			_play(_crumble, at, -3.0, 0.9)
		&"rock_dented":
			var bite := clampf(float(details.get("depth", 0.05)) / 0.2, 0.0, 1.0)
			_play(_crumble, at, lerpf(-15.0, -7.0, bite), lerpf(1.7, 1.3, bite))
		&"ground_dented":
			var size := clampf(float(details.get("radius", 0.4)) / 1.5, 0.0, 1.0)
			var soft: bool = details.get("material", TerrainMaterials.SOIL) == TerrainMaterials.SOIL
			_play(_crumble, at, lerpf(-12.0, -1.0, size) - (0.0 if soft else 4.0), lerpf(1.25, 0.7, size) * (1.0 if soft else 1.3))
		&"rock_extracted":
			var heft := Rock.heft_of(details.get("mass", 50.0))
			# The pitch scales both the pitch and the length: heavier is lower and longer.
			if heft < 0.4:
				_play(_light_boom, at, lerpf(-4.0, 0.0, heft / 0.4), lerpf(1.2, 0.85, heft / 0.4))
			else:
				_play(_heavy_boom, at, lerpf(0.0, 4.0, (heft - 0.4) / 0.6), lerpf(1.1, 0.75, (heft - 0.4) / 0.6))
		&"rock_severed":
			var heft := Rock.heft_of(details.get("mass", 500.0))
			_play(_heavy_boom, at, lerpf(1.0, 6.0, heft), lerpf(0.95, 0.55, heft))
			_play(_light_boom, at, -2.0, 0.7) # The sharp crack of the cut, over the boom.
		&"strain_started":
			_strain_source = details.get("source", 0)
			_strain_heft = Rock.heft_of(details.get("mass", 500.0))
			_strain_duration = maxf(float(details.get("duration", 1.0)), 0.05)
			_strain_elapsed = 0.0
			_rumble_voice.global_position = at
			_rumble_voice.volume_db = -16.0
			_rumble_voice.play(randf() * _rumble.get_length())
		&"strain_changed":
			if details.get("source", 0) == _strain_source:
				_strain_heft = Rock.heft_of(details.get("mass", 500.0))
				_strain_duration = maxf(float(details.get("duration", 1.0)), 0.05)
		&"strain_ended":
			if details.get("source", 0) == _strain_source:
				_strain_duration = 0.0


## A rock knocking into the ground or another rock (see Rock): a thud on the ground, a clack of
## stone on stone, both for a rock striking a rock that lies on the ground.
func _knock(at: Vector3, details: Dictionary) -> void:
	var strength: float = details.get("strength", 0.2)
	# A rock set down gently barely sounds; one dropped or thrown sounds full.
	var gentle := lerpf(-14.0, 0.0, clampf((float(details.get("speed", 3.0)) - Rock.MIN_KNOCK_SPEED) / 4.0, 0.0, 1.0))
	if details.get("ground", false):
		if strength < 0.45:
			var t := strength / 0.45
			_play(_light_thud, at, lerpf(-10.0, -1.0, t) + gentle, lerpf(1.25, 0.85, t))
		else:
			var t := (strength - 0.45) / 0.55
			_play(_heavy_thud, at, lerpf(-1.0, 6.0, t) + gentle, lerpf(1.1, 0.6, t))
		if details.get("stone", false):
			_play(_clack, at, lerpf(-14.0, -4.0, strength) + gentle, lerpf(1.2, 0.55, strength))
	else:
		_play(_clack, at, lerpf(-9.0, 1.0, strength) + gentle, lerpf(1.35, 0.6, strength))


## A rock breaking (see Breakage): stone cracks, soil crumbles; a shatter adds the rattle of its
## pieces. Heavier rock is deeper and louder.
func _break(at: Vector3, details: Dictionary) -> void:
	var heft := Rock.heft_of(details.get("mass", 50.0))
	var shatter: bool = details.get("mode", &"split") == &"shatter"
	if details.get("material", TerrainMaterials.STONE) == TerrainMaterials.SOIL:
		_play(_crumble, at, lerpf(-5.0, 4.0, heft) + (1.5 if shatter else 0.0), lerpf(1.15, 0.65, heft))
		return
	_play(_crack, at, lerpf(-3.0, 5.0, heft), lerpf(1.2, 0.6, heft))
	if shatter:
		_play(_crumble, at, lerpf(-9.0, -1.0, heft), lerpf(1.6, 1.0, heft))


## A water sound, WATER_QUIETER_DB below `volume_db` and quieter still while other water sounds
## were just heard.
func _play_water(stream: AudioStream, at: Vector3, volume_db: float, pitch: float) -> void:
	_play(stream, at, volume_db - WATER_QUIETER_DB - minf(_water_crowd * WATER_CROWD_DB, WATER_CROWD_MAX_DB), pitch)
	_water_crowd += 1.0


func _stop_rumble() -> void:
	_strain_duration = 0.0
	_rumble_voice.stop()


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
	var fade := int(0.02 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade # No click at the end.
	return _to_wav(samples, 0.9, false)


## A dull thud of `seconds`: something heavy landing on the ground. A low thump whose pitch drops
## from `start_hz` to `end_hz` (fading over `body_decay` s) with the soft smack of the contact, a
## deep rumble of the ground fading over `rumble_decay` s, and gravel scattering (`gravel` 0..1).
## No bright crack: it is a blow on the ground, not the ground breaking.
static func _make_thud(start_hz: float, end_hz: float, body_decay: float, rumble_decay: float, gravel: float, seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var smack_k := 1.0 - exp(-TAU * 700.0 / MIX_RATE)
	var deep_k := 1.0 - exp(-TAU * 110.0 / MIX_RATE)
	var grain_k := 1.0 - exp(-TAU * 2600.0 / MIX_RATE)
	var phase := 0.0
	var smack := 0.0
	var deep := 0.0
	var grain := 0.0
	var pebble := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		phase += TAU * lerpf(end_hz, start_hz, exp(-t / 0.045)) / MIX_RATE
		var body := (sin(phase) + 0.25 * sin(2.0 * phase)) * exp(-t / body_decay) * (1.0 - exp(-t / 0.002))
		var noise := rng.randf_range(-1.0, 1.0)
		smack += (noise - smack) * smack_k
		deep += (noise - deep) * deep_k
		grain += (rng.randf_range(-1.0, 1.0) - grain) * grain_k
		# Pebbles knocked loose, thinning out after the blow.
		if rng.randf() < 0.004 * gravel * exp(-t / 0.25):
			pebble = rng.randf_range(0.4, 1.0)
		pebble *= 0.992
		var value := tanh(1.6 * (1.3 * body + 1.6 * smack * exp(-t / 0.025) + 6.0 * deep * exp(-t / rumble_decay) + 0.8 * grain * pebble))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var fade := int(0.04 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade
	return _to_wav(samples, 0.9, false)


## A clack of `seconds`: stone striking stone. A few hard, inharmonic ringing tones that die
## almost at once, the click of the contact and a short knock under them for weight.
static func _make_clack(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	# Ringing tones of the stone: frequency (Hz), decay (s), loudness.
	var modes := [Vector3(690.0, 0.04, 1.0), Vector3(1270.0, 0.028, 0.7), Vector3(1960.0, 0.018, 0.5), Vector3(2870.0, 0.011, 0.35)]
	var click_k := 1.0 - exp(-TAU * 4500.0 / MIX_RATE)
	var click := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		var value := 0.0
		for mode: Vector3 in modes:
			value += sin(TAU * mode.x * t) * exp(-t / mode.y) * mode.z
		click += (rng.randf_range(-1.0, 1.0) - click) * click_k
		value += 1.4 * click * exp(-t / 0.004)
		value += 0.9 * sin(TAU * 210.0 * t) * exp(-t / 0.03)
		value = tanh(1.5 * value * (1.0 - exp(-t / 0.0004)))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var fade := int(0.02 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade
	return _to_wav(samples, 0.85, false)


## A crack of `seconds`: stone splitting. A sharp snap (a burst of bright noise lasting a few
## milliseconds), the stone ringing for a moment (inharmonic tones, higher and shorter than a
## clack), a low knock for its weight and a crunch of grains giving way that thins out after it.
static func _make_crack(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 67
	var modes := [Vector3(1130.0, 0.03, 0.8), Vector3(1890.0, 0.02, 0.6), Vector3(3050.0, 0.012, 0.45), Vector3(4300.0, 0.007, 0.3)]
	var snap_k := 1.0 - exp(-TAU * 6000.0 / MIX_RATE)
	var grain_k := 1.0 - exp(-TAU * 3200.0 / MIX_RATE)
	var snap := 0.0
	var grain := 0.0
	var crunch := 0.0
	var phase := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		var value := 0.0
		for mode: Vector3 in modes:
			value += sin(TAU * mode.x * t) * exp(-t / mode.y) * mode.z
		snap += (rng.randf_range(-1.0, 1.0) - snap) * snap_k
		value += 2.2 * snap * exp(-t / 0.003)
		phase += TAU * lerpf(70.0, 160.0, exp(-t / 0.03)) / MIX_RATE
		value += 1.1 * sin(phase) * exp(-t / 0.07)
		# Grains giving way along the crack, thinning out.
		grain += (rng.randf_range(-1.0, 1.0) - grain) * grain_k
		if rng.randf() < 0.012 * exp(-t / 0.12):
			crunch = rng.randf_range(0.5, 1.0)
		crunch *= 0.985
		value += 1.3 * grain * crunch
		value = tanh(1.5 * value * (1.0 - exp(-t / 0.0003)))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var fade := int(0.05 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade
	return _to_wav(samples, 0.9, false)


## A crumble of `seconds`: earth breaking up. A dull thump, a gritty burst of dark noise that dies
## away, and clods and grains pattering down after it. Played high and quiet, it is a crunch.
static func _make_crumble(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var dark_k := 1.0 - exp(-TAU * 900.0 / MIX_RATE)
	var grit_k := 1.0 - exp(-TAU * 2400.0 / MIX_RATE)
	var dark := 0.0
	var grit := 0.0
	var clod := 0.0
	var phase := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		dark += (noise - dark) * dark_k
		grit += (rng.randf_range(-1.0, 1.0) - grit) * grit_k
		phase += TAU * lerpf(55.0, 120.0, exp(-t / 0.04)) / MIX_RATE
		var thump := sin(phase) * exp(-t / 0.08)
		var burst := (1.0 - exp(-t / 0.004)) * exp(-t / (seconds * 0.22))
		if rng.randf() < 0.006 * exp(-t / (seconds * 0.4)):
			clod = rng.randf_range(0.4, 1.0)
		clod *= 0.99
		var value := tanh(1.8 * (1.2 * thump + 3.5 * dark * burst + 1.0 * grit * clod))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var fade := int(0.06 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade
	return _to_wav(samples, 0.85, false)


## A seamless loop of `seconds` of rock grinding on rock: a deep rumble (dark noise) that swells
## and ebbs unevenly, with gritty crackles over it.
static func _make_rumble(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var blend := int(0.25 * MIX_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var deep_k := 1.0 - exp(-TAU * 90.0 / MIX_RATE)
	var low_k := 1.0 - exp(-TAU * 260.0 / MIX_RATE)
	var grit_k := 1.0 - exp(-TAU * 1800.0 / MIX_RATE)
	var deep := 0.0
	var low := 0.0
	var grit := 0.0
	var crackle := 0.0
	var raw := PackedFloat32Array()
	raw.resize(count + blend)
	for i in count + blend:
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		deep += (noise - deep) * deep_k
		low += (noise - low) * low_k
		grit += (rng.randf_range(-1.0, 1.0) - grit) * grit_k
		if rng.randf() < 0.0015:
			crackle = 1.0 # A grain of rock giving way.
		crackle *= 0.995
		var swell := 0.75 + 0.25 * sin(TAU * 0.9 * t) * sin(TAU * 0.37 * t + 1.0)
		raw[i] = tanh(2.2 * ((7.0 * deep + 1.5 * low) * swell + 0.9 * grit * crackle))
	# Blend the extra end into the start, so the loop has no seam.
	var samples := raw.slice(0, count)
	for i in blend:
		var w := float(i) / blend
		samples[i] = samples[i] * w + raw[count + i] * (1.0 - w)
	var peak := 0.001
	for value in samples:
		peak = maxf(peak, absf(value))
	for i in count:
		samples[i] /= peak
	return _to_wav(samples, 0.8, true)


## A splash of `seconds`: a plop (a tone dropping fast to `plop_hz`, the air pocket closing), a
## wash of noise that fades out (the water thrown up and falling back, darker and stronger with
## `weight` 0..1) and a few bubbles bursting in its tail.
static func _make_splash(seconds: float, plop_hz: float, weight: float, bubbles: int) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var hiss_k := 1.0 - exp(-TAU * 5200.0 / MIX_RATE)
	var wash_k := 1.0 - exp(-TAU * lerpf(1400.0, 500.0, weight) / MIX_RATE)
	var hiss := 0.0
	var wash := 0.0
	var phase := 0.0
	var bubble_phase := 0.0
	var bubble_hz := 0.0
	var bubble_start := -1.0
	var next_bubble := seconds * 0.25
	var peak := 0.001
	for i in count:
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		hiss += (noise - hiss) * hiss_k
		wash += (noise - wash) * wash_k
		var envelope := (1.0 - exp(-t / 0.006)) * exp(-t / (seconds * 0.3))
		phase += TAU * lerpf(plop_hz, plop_hz * 3.0, exp(-t / 0.015)) / MIX_RATE
		var plop := sin(phase) * exp(-t / 0.06)
		if bubbles > 0 and t >= next_bubble:
			bubble_start = t
			bubble_hz = rng.randf_range(700.0, 1600.0)
			next_bubble = t + rng.randf_range(0.05, seconds * 0.6 / bubbles)
		var bubble := 0.0
		if bubble_start >= 0.0:
			var age := t - bubble_start
			bubble_phase += TAU * bubble_hz * (1.0 + age * 6.0) / MIX_RATE
			bubble = sin(bubble_phase) * exp(-age / 0.025) * exp(-t / seconds)
		var value := tanh(1.6 * (0.6 * hiss * envelope + (1.5 + 2.0 * weight) * wash * envelope + 0.7 * plop + 0.25 * bubble))
		samples[i] = value
		peak = maxf(peak, absf(value))
	var fade := int(0.03 * MIX_RATE)
	for i in count:
		samples[i] /= peak
		if i > count - fade:
			samples[i] *= float(count - i) / fade
	return _to_wav(samples, 0.8, false)


## A whoosh of `seconds`: air rushing past, swelling and dying away, its tone rising then
## falling as it passes. Played lower for a dive, higher for a jump in the air.
static func _make_whoosh(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var low := 0.0
	var band := 0.0
	var peak := 0.001
	for i in count:
		var t := float(i) / count
		var swell := pow(sin(PI * t), 1.5)
		# A noise band whose centre sweeps up and back down (a state-variable filter).
		var f := 2.0 * sin(PI * lerpf(500.0, 2400.0, sin(PI * minf(t * 1.3, 1.0))) / MIX_RATE)
		var noise := rng.randf_range(-1.0, 1.0)
		low += f * band
		var high := noise - low - 0.9 * band
		band += f * high
		samples[i] = band * swell
		peak = maxf(peak, absf(samples[i]))
	for i in count:
		samples[i] /= peak
	return _to_wav(samples, 0.7, false)


static func _to_wav(samples: PackedFloat32Array, gain: float, loop: bool) -> AudioStreamWAV:
	var count := samples.size()
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav
