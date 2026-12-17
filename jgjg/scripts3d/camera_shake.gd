# CameraShake — самостоятельный скрипт тряски для Camera3D на базе trauma + FastNoiseLite.
# Можно повесить напрямую на любую Camera3D или использовать как базовый класс.
# Использует встроенные свойства Camera3D.h_offset и Camera3D.v_offset, поэтому НЕ
# ломает слежение/интерполяцию global_position камеры.
class_name CameraShake
extends Camera3D

@export var decay_rate: float = 1.8            # скорость затухания trauma в секунду
@export var max_offset: Vector2 = Vector2(0.45, 0.35) # макс. смещение h_offset / v_offset (м)
@export var noise_speed: float = 38.0          # скорость пробега по шуму Перлина/Симплекса
@export var trauma_power: float = 2.0          # нелинейность (trauma^2 даёт сочный пик и мягкий хвост)

var trauma: float = 0.0
var _noise: FastNoiseLite = FastNoiseLite.new()
var _noise_t: float = 0.0


func _ready() -> void:
	_noise.seed = randi()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.9


# Вызывать при данке (например add_trauma(0.85)) или блок-шоте (add_trauma(0.55)).
func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


func _process(delta: float) -> void:
	if trauma <= 0.0:
		h_offset = 0.0
		v_offset = 0.0
		return
	_noise_t += delta * noise_speed
	var shake: float = pow(trauma, trauma_power)
	h_offset = _noise.get_noise_2d(_noise_t, 0.0) * max_offset.x * shake
	v_offset = _noise.get_noise_2d(0.0, _noise_t) * max_offset.y * shake
	trauma = maxf(0.0, trauma - decay_rate * delta)
