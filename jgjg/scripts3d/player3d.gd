# 3D-игрок: низкополигональная фигура (тело/голова/руки/ноги), анимация бега,
# позы броска/данка, прыжок. Модель собирается в коде из примитивов.
class_name Player3D
extends Node3D

const BASE_SPEED := 3.2      # м/с
const JUMP_G := 15.0
const STUCK_TIME := 0.5      # сколько секунд «упёрся», чтобы включить обход
const UNSTUCK_TIME := 0.6    # длительность обходного шага
const SPRINT_MULT := 1.45    # множитель скорости бега (спринт)
const SPRINT_DRAIN := 25.0   # расход выносливости в секунду при спринте
const STAMINA_REGEN := 15.0  # восстановление выносливости в секунду без спринта
const EXHAUST_RECOVER := 20.0 # порог (20%), до которого спринт заблокирован после нуля

var stats: PlayerStats
var side: int = 0
var controlled: bool = false
var has_ball: bool = false
var desired_dir: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var stun: float = 0.0
var stamina: float = 100.0
var mark: Player3D = null
var screen_target: Player3D = null
var screen_timer: float = 0.0

# --- AI: задержка реакции и отложенные решения ---
var reaction_delay: float = 0.3      # 0.2..0.4 с — "человечность" бота
var pending_action: String = ""      # решение, ожидающее срабатывания
var pending_arg: int = 0
var pending_timer: float = 0.0
var contact_timer: float = 0.0       # сколько защитник стоит вплотную к игроку
var track_timer: float = 0.0         # таймер запаздывающего слежения
var tracked_pos: Vector3 = Vector3.ZERO
var steal_cd: float = 0.0            # персональный кулдаун перехвата

# --- антизастревание (только для AI) ---
var _stuck_time: float = 0.0
var _unstuck_time: float = 0.0
var unstuck_dir: Vector3 = Vector3.ZERO

# --- бег/спринт, выносливость, характеристики (RPG) и заслон ---
var sprinting: bool = false          # Shift — ускорение бега
var exhausted: bool = false          # упала до 0 -> ждём восстановления до 20%
var attributes: PlayerAttributes     # бейджи и характеристики
var roll_mode: int = 0               # 0 = нет, 1 = Roll (под кольцо), 2 = Pop (за дугу)
var screen_roll_timer: float = 0.0

# --- 3D-индикаторы: кольцо под ногами активного игрока и стрелка цели паса ---
var active_ring: MeshInstance3D = null
var pass_arrow: MeshInstance3D = null

var visual: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var anim_t: float = 0.0
var pose: String = "idle"
var pose_timer: float = 0.0
var jump_y: float = 0.0
var jump_v: float = 0.0


func setup(p_stats: PlayerStats, p_side: int) -> void:
	stats = p_stats
	side = p_side
	stamina = p_stats.stamina_max
	_build()


func _build() -> void:
	visual = Node3D.new()
	add_child(visual)

	var team_col: Color = Color(0.18, 0.44, 0.96) if side == 0 else Color(0.90, 0.22, 0.24)
	var jersey := StandardMaterial3D.new()
	jersey.albedo_color = team_col
	jersey.roughness = 0.65
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.96, 0.96, 0.98)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.76, 0.58, 0.44)
	var shorts := StandardMaterial3D.new()
	shorts.albedo_color = team_col.darkened(0.22)
	var shoes := StandardMaterial3D.new()
	shoes.albedo_color = Color(0.12, 0.12, 0.14)

	# 1) Торс — баскетбольная майка без рукавов (CylinderMesh) + открытая шея/плечи телесного цвета
	var upper_skin := SphereMesh.new()
	upper_skin.radius = 0.255
	upper_skin.height = 0.34
	_add_part(upper_skin, skin, Vector3(0, 1.48, 0), visual)

	var jersey_mesh := CylinderMesh.new()
	jersey_mesh.top_radius = 0.245
	jersey_mesh.bottom_radius = 0.265
	jersey_mesh.height = 0.56
	_add_part(jersey_mesh, jersey, Vector3(0, 1.24, 0), visual)

	# Белый кант горловины майки
	var collar_mesh := TorusMesh.new()
	collar_mesh.inner_radius = 0.14
	collar_mesh.outer_radius = 0.175
	var collar := _add_part(collar_mesh, trim, Vector3(0, 1.53, 0), visual)
	collar.scale = Vector3(1.0, 0.35, 1.0)

	# Номер игрока на спине и груди майки (Label3D)
	var num_text: String = str(stats.number if stats != null else 1)
	var back_num := Label3D.new()
	back_num.name = "BackNumber"
	back_num.text = num_text
	back_num.font_size = 48
	back_num.pixel_size = 0.0055
	back_num.modulate = Color(0.98, 0.98, 1.0)
	back_num.outline_modulate = Color(0.05, 0.05, 0.08)
	back_num.outline_size = 8
	back_num.position = Vector3(0, 1.27, -0.268)
	back_num.rotation.y = PI
	visual.add_child(back_num)

	var front_num := Label3D.new()
	front_num.name = "FrontNumber"
	front_num.text = num_text
	front_num.font_size = 42
	front_num.pixel_size = 0.0050
	front_num.modulate = Color(0.98, 0.98, 1.0)
	front_num.outline_modulate = Color(0.05, 0.05, 0.08)
	front_num.outline_size = 7
	front_num.position = Vector3(0, 1.28, 0.268)
	visual.add_child(front_num)

	# 2) Баскетбольные шорты цвета команды (пояс + штанины на бёдрах)
	var waist_mesh := CylinderMesh.new()
	waist_mesh.top_radius = 0.265
	waist_mesh.bottom_radius = 0.275
	waist_mesh.height = 0.22
	_add_part(waist_mesh, shorts, Vector3(0, 0.87, 0), visual)

	# 3) Голова + уличная повязка (Headband из TorusMesh цвета команды)
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.20
	head_mesh.height = 0.40
	_add_part(head_mesh, skin, Vector3(0, 1.86, 0), visual)

	var band_mesh := TorusMesh.new()
	band_mesh.inner_radius = 0.175
	band_mesh.outer_radius = 0.212
	var headband := _add_part(band_mesh, jersey, Vector3(0, 1.93, 0), visual)
	headband.name = "Headband"
	headband.scale = Vector3(1.0, 0.42, 1.0)

	# 4) Открытые руки без рукавов (отдельные капсулы телесного цвета от плеч + напульсники)
	arm_l = Node3D.new()
	arm_l.position = Vector3(-0.34, 1.50, 0)
	visual.add_child(arm_l)
	arm_r = Node3D.new()
	arm_r.position = Vector3(0.34, 1.50, 0)
	visual.add_child(arm_r)
	var shoulder_mesh := SphereMesh.new()
	shoulder_mesh.radius = 0.115
	shoulder_mesh.height = 0.23
	_add_part(shoulder_mesh, skin, Vector3(0, -0.02, 0), arm_l)
	_add_part(shoulder_mesh, skin, Vector3(0, -0.02, 0), arm_r)
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.095
	arm_mesh.height = 0.68
	_add_part(arm_mesh, skin, Vector3(0, -0.34, 0), arm_l)
	_add_part(arm_mesh, skin, Vector3(0, -0.34, 0), arm_r)
	var wrist_mesh := CylinderMesh.new()
	wrist_mesh.top_radius = 0.102
	wrist_mesh.bottom_radius = 0.102
	wrist_mesh.height = 0.09
	_add_part(wrist_mesh, jersey, Vector3(0, -0.54, 0), arm_l)
	_add_part(wrist_mesh, jersey, Vector3(0, -0.54, 0), arm_r)

	# 5) Ноги: сверху широкие штанины шорт цвета команды, снизу голени телесного цвета + кроссовки
	leg_l = Node3D.new()
	leg_l.position = Vector3(-0.15, 0.82, 0)
	visual.add_child(leg_l)
	leg_r = Node3D.new()
	leg_r.position = Vector3(0.15, 0.82, 0)
	visual.add_child(leg_r)
	var short_leg_mesh := CylinderMesh.new()
	short_leg_mesh.top_radius = 0.145
	short_leg_mesh.bottom_radius = 0.155
	short_leg_mesh.height = 0.36
	_add_part(short_leg_mesh, shorts, Vector3(0, -0.18, 0), leg_l)
	_add_part(short_leg_mesh, shorts, Vector3(0, -0.18, 0), leg_r)
	var calf_mesh := CapsuleMesh.new()
	calf_mesh.radius = 0.10
	calf_mesh.height = 0.50
	_add_part(calf_mesh, skin, Vector3(0, -0.52, 0), leg_l)
	_add_part(calf_mesh, skin, Vector3(0, -0.52, 0), leg_r)
	var shoe_mesh := BoxMesh.new()
	shoe_mesh.size = Vector3(0.22, 0.12, 0.34)
	_add_part(shoe_mesh, shoes, Vector3(0, -0.76, 0.05), leg_l)
	_add_part(shoe_mesh, shoes, Vector3(0, -0.76, 0.05), leg_r)

	_build_indicators()


# Создаёт дочерние ноды индикации:
# 1) ActiveRing — светящееся плоское 3D-кольцо (TorusMesh) под ногами активного игрока;
# 2) PassArrow — полупрозрачная стрелка-конус над головой тиммейта-цели паса.
func _build_indicators() -> void:
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.42
	ring_mesh.outer_radius = 0.54
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 12
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.2, 0.95, 1.0, 0.9)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.2, 0.95, 1.0)
	ring_mat.emission_energy_multiplier = 2.2
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	active_ring = MeshInstance3D.new()
	active_ring.name = "ActiveRing"
	active_ring.mesh = ring_mesh
	active_ring.material_override = ring_mat
	active_ring.position = Vector3(0, 0.03, 0)
	active_ring.scale = Vector3(1.0, 0.25, 1.0)
	active_ring.visible = false
	add_child(active_ring)

	var arrow_mesh := CylinderMesh.new()
	arrow_mesh.top_radius = 0.22
	arrow_mesh.bottom_radius = 0.0
	arrow_mesh.height = 0.38
	arrow_mesh.radial_segments = 12
	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.albedo_color = Color(0.35, 1.0, 0.55, 0.65)
	arrow_mat.emission_enabled = true
	arrow_mat.emission = Color(0.35, 1.0, 0.55)
	arrow_mat.emission_energy_multiplier = 1.8
	arrow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pass_arrow = MeshInstance3D.new()
	pass_arrow.name = "PassArrow"
	pass_arrow.mesh = arrow_mesh
	pass_arrow.material_override = arrow_mat
	pass_arrow.position = Vector3(0, 2.38, 0)
	pass_arrow.visible = false
	add_child(pass_arrow)


func set_active_indicator(active: bool) -> void:
	controlled = active
	if active_ring != null:
		active_ring.visible = active


func set_pass_target_indicator(is_target: bool) -> void:
	if pass_arrow != null:
		pass_arrow.visible = is_target


func _add_part(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _physics_process(delta: float) -> void:
	if stats == null:
		return
	steal_cd = maxf(0.0, steal_cd - delta)
	if screen_timer > 0.0:
		screen_timer -= delta
	if pose_timer > 0.0:
		pose_timer -= delta
		if pose_timer <= 0.0:
			pose = "idle"

	var max_stamina: float = stats.stamina_max
	var moving: bool = Vector2(desired_dir.x, desired_dir.z).length() > 0.08
	# Система выносливости (0..100):
	# - при зажатом Shift и движении тратится 25 ед/с;
	# - если упала до 0, включается exhausted и спринт отключён, пока не наберётся >= 20%;
	# - без спринта восстанавливается 15 ед/с.
	if exhausted and stamina >= EXHAUST_RECOVER:
		exhausted = false
	var can_sprint: bool = sprinting and moving and not exhausted and stamina > 0.0
	if can_sprint:
		stamina = maxf(0.0, stamina - SPRINT_DRAIN * delta)
		if stamina <= 0.0:
			stamina = 0.0
			exhausted = true
			can_sprint = false
	else:
		stamina = minf(max_stamina, stamina + STAMINA_REGEN * delta)
		if exhausted and stamina >= EXHAUST_RECOVER:
			exhausted = false

	var speed: float = BASE_SPEED * (0.65 + 0.35 * (stamina / max_stamina)) * (stats.speed / 70.0)
	if can_sprint:
		speed *= SPRINT_MULT

	if stun > 0.0:
		stun -= delta
		velocity = velocity.lerp(Vector3.ZERO, clampf(delta * 6.0, 0.0, 1.0))
	elif _unstuck_time > 0.0:
		# Временный обход препятствия/толпы: шаг в сторону-назад.
		_unstuck_time -= delta
		velocity = unstuck_dir * speed
		yaw = atan2(unstuck_dir.x, unstuck_dir.z)
	else:
		var d: Vector3 = desired_dir
		if Vector2(d.x, d.z).length() > 1.0:
			d = Vector3(d.x, 0, d.z).normalized()
		velocity = Vector3(d.x, 0, d.z) * speed
		if Vector2(d.x, d.z).length() > 0.05:
			yaw = atan2(d.x, d.z)

	# Перемещение строго через velocity в _physics_process (не трогаем transform напрямую).
	var before := position
	position.x = clampf(position.x + velocity.x * delta, -7.0, 7.0)
	position.z = clampf(position.z + velocity.z * delta, -8.0, 7.5)
	_update_stuck(delta, before)

	if jump_y > 0.0 or jump_v > 0.0:
		jump_v -= JUMP_G * delta
		jump_y += jump_v * delta
		if jump_y <= 0.0:
			jump_y = 0.0
			jump_v = 0.0

	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 10.0, 0.0, 1.0))
	if pass_arrow != null and pass_arrow.visible:
		pass_arrow.position.y = 2.35 + sin(Time.get_ticks_msec() * 0.008) * 0.08
		pass_arrow.rotation.y += delta * 2.5
	_animate(delta)


func _animate(delta: float) -> void:
	var hs: float = Vector2(velocity.x, velocity.z).length()
	var f: float = clampf(hs / BASE_SPEED, 0.0, 1.2)
	anim_t += delta * (7.0 * f)
	if pose == "shoot":
		arm_l.rotation.x = -2.4
		arm_r.rotation.x = -2.4
		leg_l.rotation.x = 0.1
		leg_r.rotation.x = -0.1
		visual.position.y = jump_y
	elif pose == "dunk":
		arm_r.rotation.x = -2.9
		arm_l.rotation.x = -1.2
		leg_l.rotation.x = 0.45
		leg_r.rotation.x = 0.45
		visual.position.y = jump_y
	elif pose == "reach":
		# выпад рукой при попытке перехвата
		arm_l.rotation.x = -1.6
		arm_r.rotation.x = -1.6
		leg_l.rotation.x = 0.25
		leg_r.rotation.x = -0.25
		visual.position.y = jump_y
	else:
		var sw: float = sin(anim_t) * f
		leg_l.rotation.x = sw * 0.8
		leg_r.rotation.x = -sw * 0.8
		arm_l.rotation.x = -sw * 0.6
		arm_r.rotation.x = sw * 0.6
		visual.position.y = jump_y + absf(sin(anim_t)) * 0.04 * f


func set_pose(p: String, t: float) -> void:
	pose = p
	pose_timer = t


func start_jump(v: float) -> void:
	jump_v = v


func is_stunned() -> bool:
	return stun > 0.0


# Детектор застревания: AI хочет идти, но почти не сместился (упёрся в границу
# площадки или в скопление игроков). Через STUCK_TIME включается обходной шаг.
func _update_stuck(delta: float, before: Vector3) -> void:
	if controlled:
		_stuck_time = 0.0
		return
	var intended: float = minf(Vector2(desired_dir.x, desired_dir.z).length(), 1.0)
	var moved: float = Vector2(position.x - before.x, position.z - before.z).length()
	var expected: float = intended * BASE_SPEED * delta
	if intended > 0.3 and moved < expected * 0.35:
		_stuck_time += delta
	else:
		_stuck_time = maxf(0.0, _stuck_time - delta * 2.0)
	if _stuck_time >= STUCK_TIME:
		_stuck_time = 0.0
		_start_unstuck()


# Обходной шаг: сдвигаемся вбок и слегка назад от желаемого направления.
func _start_unstuck() -> void:
	var d: Vector3 = desired_dir
	if Vector2(d.x, d.z).length() < 0.05:
		d = Vector3(0, 0, -1)
	d = Vector3(d.x, 0, d.z).normalized()
	var lateral := Vector3(-d.z, 0, d.x)
	var side_sign: float = 1.0 if randf() < 0.5 else -1.0
	unstuck_dir = (lateral * side_sign - d * 0.5).normalized()
	_unstuck_time = UNSTUCK_TIME


func hand_position() -> Vector3:
	return to_global(Vector3(0.42, 0.9, 0.15))