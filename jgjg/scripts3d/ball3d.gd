# 3D-мяч. Состояния: в руках (с анимацией дриблинга), свободный (отскок с гравитацией),
# в полёте (параболический бросок/пас).
class_name Ball3D
extends Node3D

enum State { HELD, LOOSE, FLIGHT, PASSING }

const PASS_SPEED := 18.0                  # скорость полёта паса, м/с

var state: int = State.HELD
# ЕДИНСТВЕННЫЙ владелец мяча (Single Source of Truth). Двое владеть не могут.
var current_owner: Player3D = null
var velocity: Vector3 = Vector3.ZERO
var dribble_t: float = 0.0
var flight_from: Vector3
var flight_to: Vector3
var flight_t: float = 0.0
var flight_dur: float = 1.0
var peak: float = 1.0
var on_arrive: Callable
var on_bounce: Callable                   # колбэк стука об асфальт (для AudioManager)
var pass_sender_side: int = -1            # команда, отдавшая пас (для проверки перехвата)
var pass_target: Player3D = null          # принимающий тиммейт
var shadow_decal: Decal = null            # фейковая круглая тень прямо под мячом на земле
var _prev_sin: float = 0.0


func _ready() -> void:
	var s := SphereMesh.new()
	s.radius = 0.13
	s.height = 0.26
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.9, 0.46, 0.12)
	var mi := MeshInstance3D.new()
	mi.mesh = s
	mi.material_override = m
	add_child(mi)
	_setup_shadow_decal()
	global_position = Vector3(0, 0.13, 0)


# Создаём ноду Decal с радиальным градиентом: проекционный бокс высокий по Y,
# а сама нода каждый кадр прижимается к Y = 0.0 под X/Z мяча, поэтому тень
# НИКОГДА не исчезает, даже когда мяч взлетает высоко по дуге.
func _setup_shadow_decal() -> void:
	shadow_decal = Decal.new()
	shadow_decal.name = "BallShadowDecal"
	shadow_decal.size = Vector3(0.55, 4.0, 0.55)
	shadow_decal.upper_fade = 0.01
	shadow_decal.lower_fade = 0.01
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.0)])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 64
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	shadow_decal.texture_albedo = tex
	add_child(shadow_decal)


func _process(delta: float) -> void:
	match state:
		State.HELD:
			if current_owner == null:
				return
			dribble_t += delta * 9.0
			var s_val: float = absf(sin(dribble_t))
			# Когда фаза синуса проходит нижнюю точку — мяч ударился об асфальт.
			if s_val < 0.18 and _prev_sin >= 0.18 and on_bounce.is_valid():
				on_bounce.call()
			_prev_sin = s_val
			var target: Vector3 = current_owner.hand_position()
			target.y = 0.13 + s_val * 0.85
			global_position = target
		State.LOOSE:
			velocity.y -= 12.0 * delta
			global_position += velocity * delta
			if global_position.y <= 0.13:
				global_position.y = 0.13
				if absf(velocity.y) > 1.2 and on_bounce.is_valid():
					on_bounce.call()
				velocity.y = -velocity.y * 0.5
				velocity.x *= 0.75
				velocity.z *= 0.75
			global_position.x = clampf(global_position.x, -7.0, 7.0)
			global_position.z = clampf(global_position.z, -8.0, 7.5)
		State.FLIGHT:
			flight_t += delta
			var k: float = clampf(flight_t / flight_dur, 0.0, 1.0)
			# Квадратичная кривая Безье B(k) = (1-k)^2 * P0 + 2(1-k)k * P1 + k^2 * P2
			var mid: Vector3 = (flight_from + flight_to) * 0.5
			var ctrl: Vector3 = Vector3(mid.x, maxf(flight_from.y, flight_to.y) + peak * 2.0, mid.z)
			var omt: float = 1.0 - k
			global_position = (omt * omt) * flight_from + (2.0 * omt * k) * ctrl + (k * k) * flight_to
			if k >= 1.0:
				state = State.LOOSE
				velocity = Vector3.ZERO
				if on_arrive.is_valid():
					var cb: Callable = on_arrive
					on_arrive = Callable()
					cb.call()
		State.PASSING:
			# Мяч летит со скоростью PASS_SPEED (18 м/с) по лёгкой дуге к принимающему игроку.
			if pass_target != null:
				flight_to = pass_target.position + Vector3(0.0, 1.1, 0.0)
			flight_t += delta
			var kp: float = clampf(flight_t / flight_dur, 0.0, 1.0)
			var p_pass: Vector3 = flight_from.lerp(flight_to, kp)
			p_pass.y += sin(kp * PI) * peak
			global_position = p_pass
			if kp >= 1.0:
				var cb_pass: Callable = on_arrive
				on_arrive = Callable()
				pass_target = null
				pass_sender_side = -1
				if cb_pass.is_valid():
					cb_pass.call()
	_update_shadow_decal()


# Держим Decal строго на уровне асфальта (Y = 0) под X/Z мяча, чтобы игрок всегда
# видел точку приземления. С высотой мяча тень чуть расширяется, но остаётся чёткой.
func _update_shadow_decal() -> void:
	if shadow_decal == null:
		return
	shadow_decal.global_position = Vector3(global_position.x, 0.0, global_position.z)
	var h: float = clampf(global_position.y - 0.13, 0.0, 5.0)
	var radius: float = lerpf(0.48, 0.78, h / 5.0)
	shadow_decal.size = Vector3(radius, 4.0, radius)
	shadow_decal.modulate = Color(1.0, 1.0, 1.0, lerpf(0.85, 0.5, h / 5.0))


# Строгая смена владельца. Гарантирует, что ровно ОДИН игрок владеет мячом:
# у предыдущего владельца ВСЕГДА сбрасывается is_possessing (has_ball = false),
# и только затем мяч привязывается к новому владельцу. Двое — невозможно.
# ВАЖНО: имя set_owner конфликтует с Node.set_owner(), поэтому функция называется
# set_ball_owner(). Это и есть единственная точка входа для смены владельца.
func set_ball_owner(new_owner: Player3D) -> void:
	if new_owner == current_owner:
		return                      # тот же владелец — ничего не делаем
	if current_owner != null:
		current_owner.has_ball = false   # сначала ОБЯЗАТЕЛЬНО освобождаем прежнего
		current_owner = null
	current_owner = new_owner
	if current_owner != null:
		current_owner.has_ball = true
		state = State.HELD
		dribble_t = 0.0
		pass_target = null
		pass_sender_side = -1
		on_arrive = Callable()


# Совместимость: attach_to == set_ball_owner (единая точка входа).
func attach_to(p: Player3D) -> void:
	set_ball_owner(p)


# Отпустить мяч: никто им не владеет.
func detach() -> void:
	set_ball_owner(null)


# Диагностика инварианта: сколько игроков сейчас считают, что владеют мячом.
# В норме всегда ≤ 1.
func owners_count(players: Array[Player3D]) -> int:
	var n: int = 0
	for p in players:
		if p.has_ball:
			n += 1
	return n


func lose_at(pos: Vector3, vel: Vector3) -> void:
	detach()
	state = State.LOOSE
	global_position = pos
	velocity = vel


# Физический отскок от обода кольца при промахе (вычисляет нормаль удара о дужку
# радиуса 0.23 м и задаёт реалистичный импульс с подбросом вверх и разбросом).
func bounce_off_rim(rim_center: Vector3, rng: RandomNumberGenerator) -> void:
	var angle: float = rng.randf_range(0.25 * PI, 0.75 * PI)
	var rim_point: Vector3 = rim_center + Vector3(cos(angle) * 0.23, 0.0, sin(angle) * 0.23)
	var out_dir: Vector3 = Vector3(cos(angle), 0.0, maxf(0.35, sin(angle))).normalized()
	var speed_h: float = rng.randf_range(2.2, 4.0)
	var vel := Vector3(out_dir.x * speed_h, rng.randf_range(2.6, 4.2), out_dir.z * speed_h)
	if on_bounce.is_valid():
		on_bounce.call()
	lose_at(rim_point, vel)


func launch(from: Vector3, to: Vector3, dur: float, p_peak: float, arrive: Callable) -> void:
	detach()
	state = State.FLIGHT
	flight_t = 0.0
	flight_dur = maxf(dur, 0.05)
	flight_from = from
	flight_to = to
	peak = p_peak
	global_position = from
	on_arrive = arrive


# Запуск паса с физической скоростью PASS_SPEED = 18.0 м/с и лёгкой дугой.
# Пока state == State.PASSING, защитники противоположной команды могут перехватить мяч.
func launch_pass(from: Vector3, target: Player3D, sender_side: int, arrive: Callable) -> void:
	detach()
	state = State.PASSING
	pass_target = target
	pass_sender_side = sender_side
	flight_from = from
	flight_to = target.position + Vector3(0.0, 1.1, 0.0)
	var dist: float = from.distance_to(flight_to)
	flight_dur = maxf(dist / PASS_SPEED, 0.08)
	flight_t = 0.0
	peak = clampf(dist * 0.045, 0.15, 0.38)
	global_position = from
	on_arrive = arrive