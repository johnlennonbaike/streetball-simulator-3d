# CameraController3D — динамический ракурс для 3v3.
# Плавно (lerp позиции + slerp кватернионов) перестраивает камеру между фазой
# АТАКИ и фазой ЗАЩИТЫ. Камера всегда стоит ЗА спиной игрока и смотрит в сторону
# кольца, поэтому видно и своих, и нападающих соперников, и само кольцо.
class_name CameraController3D
extends CameraShake

@export var follow_speed: float = 4.0    # скорость слежения позиции
@export var rotate_speed: float = 6.0    # скорость доворота (кватернионный slerp)
@export var look_height: float = 1.4     # высота точки взгляда над площадкой

# Пресеты ракурсов: дистанция за спиной, высота камеры, насколько смотреть вперёд.
const ATTACK_DIST := 6.8
const ATTACK_HEIGHT := 3.7
const ATTACK_LOOK := 2.4
const DEFENSE_DIST := 9.4
const DEFENSE_HEIGHT := 5.8
const DEFENSE_LOOK := 1.2

# --- Game Feel: тряска (trauma через CameraShake), наезд, broadcast-ракурс для реплея ---
var base_fov: float = 75.0
var _zoom: float = 0.0
var broadcast: bool = false


func _ready() -> void:
	super._ready()
	base_fov = fov


# Совместимость: старый вызов kick() делегирует в add_trauma().
func kick(strength: float) -> void:
	add_trauma(clampf(strength, 0.0, 1.0))


func zoom_punch(amount: float) -> void:
	_zoom = maxf(_zoom, amount)


func set_broadcast(on: bool) -> void:
	broadcast = on


# delta — кадровое время; defending — фаза защиты (мяч у соперника);
# focus — точка игрока (за чьей спиной ставим камеру); hoop — цель (кольцо);
# side — боковое смещение защитного ракурса (в сторону защитника).
func update_camera(delta: float, defending: bool, focus: Vector3, hoop: Vector3, side: float) -> void:
	var to_hoop := Vector3(hoop.x - focus.x, 0.0, hoop.z - focus.z)
	if to_hoop.length() < 0.01:
		to_hoop = Vector3(0.0, 0.0, -1.0)
	to_hoop = to_hoop.normalized()
	var lateral := Vector3(-to_hoop.z, 0.0, to_hoop.x)

	var desired_pos: Vector3
	var look_target: Vector3
	if broadcast:
		# Боковой «телевизионный» ракурс на центр площадки (для реплея).
		desired_pos = Vector3(13.0, 6.5, -1.0)
		look_target = Vector3(0.0, 1.6, -3.0)
	else:
		var dist: float = DEFENSE_DIST if defending else ATTACK_DIST
		var height: float = DEFENSE_HEIGHT if defending else ATTACK_HEIGHT
		var look: float = DEFENSE_LOOK if defending else ATTACK_LOOK
		# Позиция ЗА спиной (смещена от кольца), взгляд — вперёд, в сторону кольца.
		desired_pos = focus - to_hoop * dist + Vector3(0.0, height, 0.0) + lateral * side
		look_target = focus + to_hoop * look + Vector3(0.0, look_height, 0.0)

	# 1) Плавная интерполяция позиции.
	global_position = global_position.lerp(desired_pos, clampf(delta * follow_speed, 0.0, 1.0))

	# 2) Плавный поворот через slerp кватернионов (без «укачивания»).
	var dir: Vector3 = look_target - global_position
	if dir.length() >= 0.01:
		var desired_q: Quaternion = Basis.looking_at(dir, Vector3.UP).get_rotation_quaternion()
		var current_q: Quaternion = global_transform.basis.get_rotation_quaternion()
		var q: Quaternion = current_q.slerp(desired_q, clampf(delta * rotate_speed, 0.0, 1.0))
		global_transform = Transform3D(Basis(q), global_position)

	# 3) Game Feel: наезд (zoom через FOV); тряска h_offset/v_offset считается в CameraShake._process().
	if _zoom > 0.0:
		_zoom = maxf(0.0, _zoom - delta * 60.0)
	fov = base_fov - _zoom