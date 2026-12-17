# AudioManager — лёгкий менеджер звуков с пулом AudioStreamPlayer и рандомизацией
# pitch_scale (по умолчанию 0.95..1.05), чтобы стук мяча об асфальт, свистки,
# данки и отборы не звучали однообразно.
# Также умеет синтезировать процедурные SFX на лету (стук мяча, данк, свист сетки),
# если внешний AudioStream не передан.
class_name AudioManager
extends Node

@export var pool_size: int = 8
@export var min_pitch: float = 0.95
@export var max_pitch: float = 1.05

var _pool: Array[AudioStreamPlayer] = []
var _next_idx: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Предсинтезированные короткие WAV-сэмплы (чтобы стук мяча и данк работали сразу без ассетов).
var sfx_bounce: AudioStreamWAV
var sfx_dunk: AudioStreamWAV
var sfx_swish: AudioStreamWAV
var sfx_steal: AudioStreamWAV


func _ready() -> void:
	_rng.randomize()
	for i in pool_size:
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_pool.append(p)
	sfx_bounce = _make_drum_wav(0.09, 135.0, 38.0, 0.25)
	sfx_dunk = _make_drum_wav(0.22, 95.0, 24.0, 0.75)
	sfx_swish = _make_drum_wav(0.14, 420.0, 180.0, 0.85)
	sfx_steal = _make_drum_wav(0.08, 280.0, 110.0, 0.45)


# Основной метод: проиграть любой AudioStream с лёгким разбросом pitch_scale (0.95..1.05).
func play_sfx(stream: AudioStream, volume_db: float = 0.0, pitch_min: float = -1.0, pitch_max: float = -1.0) -> void:
	if stream == null or _pool.is_empty():
		return
	var p: AudioStreamPlayer = _pool[_next_idx]
	_next_idx = (_next_idx + 1) % _pool.size()
	var pmin: float = min_pitch if pitch_min < 0.0 else pitch_min
	var pmax: float = max_pitch if pitch_max < 0.0 else pitch_max
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = _rng.randf_range(pmin, pmax)
	p.play()


# Удобные обёртки для игровых событий стритбола.
func play_bounce(volume_db: float = -6.0) -> void:
	play_sfx(sfx_bounce, volume_db, 0.95, 1.05)


func play_dunk(volume_db: float = -1.0) -> void:
	play_sfx(sfx_dunk, volume_db, 0.95, 1.05)


func play_swish(volume_db: float = -4.0) -> void:
	play_sfx(sfx_swish, volume_db, 0.95, 1.05)


func play_steal(volume_db: float = -4.0) -> void:
	play_sfx(sfx_steal, volume_db, 0.95, 1.05)


# Генерация короткого ударного PCM WAV 16-bit (частотный свип + шум с экспоненциальным спадом).
func _make_drum_wav(duration: float, freq_start: float, freq_end: float, noise_mix: float) -> AudioStreamWAV:
	var mix_rate: int = 22050
	var samples: int = int(duration * mix_rate)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var phase: float = 0.0
	for i in samples:
		var t: float = float(i) / float(samples)
		var env: float = pow(1.0 - t, 2.2)
		var freq: float = lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(mix_rate)
		var tone: float = sin(phase)
		var n: float = _rng.randf_range(-1.0, 1.0)
		var sig: float = clampf((tone * (1.0 - noise_mix) + n * noise_mix) * env, -1.0, 1.0)
		var pcm: int = int(sig * 32767.0)
		data.encode_s16(i * 2, pcm)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = data
	return wav
