# Bleachers3D — процедурные уличные трибуны вдоль боковых линий корта
# с 28 стилизованными болельщиками (капсула торса + сфера головы случайных цветов).
# Метод cheer_crowd() заставляет всех зрителей 2 секунды радостно подпрыгивать
# по синусоиде с разной фазой (живая несинхронная толпа).
class_name Bleachers3D
extends Node3D

const FAN_COUNT := 28
const CHEER_DURATION := 2.0

var cheer_timer: float = 0.0
var _time: float = 0.0
var _fans: Array[Node3D] = []
var _base_y: Array[float] = []
var _phases: Array[float] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4231
	_build_stands(-8.8, 1.0)
	_build_stands(8.8, -1.0)
	_spawn_fans()


# Генерирует 3 ступени трибун вдоль боковой линии (side_x = ±8.8 м).
func _build_stands(side_x: float, inward_sign: float) -> void:
	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.24, 0.26, 0.30)
	metal_mat.roughness = 0.75
	var bench_mat := StandardMaterial3D.new()
	bench_mat.albedo_color = Color(0.52, 0.36, 0.22)
	bench_mat.roughness = 0.85

	for tier in 3:
		var step_x: float = side_x - inward_sign * float(tier) * 0.72
		var step_h: float = 0.38 + float(tier) * 0.42
		var base_box := BoxMesh.new()
		base_box.size = Vector3(0.65, step_h, 13.5)
		var base_mi := MeshInstance3D.new()
		base_mi.mesh = base_box
		base_mi.material_override = metal_mat
		base_mi.position = Vector3(step_x, step_h * 0.5, -0.5)
		add_child(base_mi)

		var plank_box := BoxMesh.new()
		plank_box.size = Vector3(0.68, 0.07, 13.6)
		var plank_mi := MeshInstance3D.new()
		plank_mi.mesh = plank_box
		plank_mi.material_override = bench_mat
		plank_mi.position = Vector3(step_x, step_h + 0.035, -0.5)
		add_child(plank_mi)


# Рассаживает 28 болельщиков на ступенях обеих трибун со случайным цветом одежды и фазой.
func _spawn_fans() -> void:
	var palette: Array[Color] = [
		Color(0.95, 0.28, 0.26),
		Color(0.24, 0.56, 0.96),
		Color(0.98, 0.78, 0.20),
		Color(0.26, 0.84, 0.48),
		Color(0.88, 0.42, 0.92),
		Color(0.96, 0.52, 0.18),
		Color(0.22, 0.86, 0.88),
		Color(0.94, 0.94, 0.96),
	]
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.78, 0.60, 0.46)

	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.20
	body_mesh.height = 0.68
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.32

	var half_fans: int = int(FAN_COUNT * 0.5)
	for i in FAN_COUNT:
		var side_sign: float = -1.0 if i < half_fans else 1.0
		var local_idx: int = i % half_fans
		var tier: int = local_idx % 3
		var row_slot: int = int(local_idx / 3.0)
		var side_x: float = 8.8 * side_sign
		var inward_sign: float = -side_sign
		var x: float = side_x - inward_sign * float(tier) * 0.72
		var y: float = 0.38 + float(tier) * 0.42 + 0.07
		var z: float = -5.6 + float(row_slot) * 2.4 + _rng.randf_range(-0.45, 0.45)

		var fan := Node3D.new()
		fan.name = "Fan_%d" % i
		fan.position = Vector3(x, y, z)
		fan.rotation.y = PI * 0.5 * inward_sign

		var shirt_mat := StandardMaterial3D.new()
		shirt_mat.albedo_color = palette[i % palette.size()]

		var torso := MeshInstance3D.new()
		torso.mesh = body_mesh
		torso.material_override = shirt_mat
		torso.position = Vector3(0, 0.36, 0)
		fan.add_child(torso)

		var head := MeshInstance3D.new()
		head.mesh = head_mesh
		head.material_override = skin_mat
		head.position = Vector3(0, 0.84, 0)
		fan.add_child(head)

		add_child(fan)
		_fans.append(fan)
		_base_y.append(y)
		_phases.append(_rng.randf_range(0.0, TAU))


# Запускает 2-секундное ликование трибун при забитом очке или данке.
func cheer_crowd(duration: float = CHEER_DURATION) -> void:
	cheer_timer = maxf(cheer_timer, duration)


func _process(delta: float) -> void:
	_time += delta
	if cheer_timer > 0.0:
		cheer_timer = maxf(0.0, cheer_timer - delta)
		var env: float = clampf(cheer_timer / 0.35, 0.0, 1.0)
		for i in _fans.size():
			var jump: float = absf(sin(_time * 12.0 + _phases[i])) * 0.30 * env
			_fans[i].position.y = _base_y[i] + jump
			_fans[i].rotation.z = sin(_time * 9.0 + _phases[i]) * 0.12 * env
	else:
		# Лёгкое «дыхание» толпы в покое
		for i in _fans.size():
			_fans[i].position.y = _base_y[i] + absf(sin(_time * 2.2 + _phases[i])) * 0.03
			_fans[i].rotation.z = 0.0
