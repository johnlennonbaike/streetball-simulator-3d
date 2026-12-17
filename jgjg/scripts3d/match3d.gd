# Match3D — движок стритбола 3x3 в 3D (вид от третьего лица, камера за спиной).
# Переиспользует ядро 2D-версии: PlayerStats, DribbleSystem, ShotSystem, Referee,
# RespectMeter, TrashTalk. Координаты метрические (1 единица = 1 метр).
#
# Управление (комбинации):
#   WASD        — движение
#   J           — БРОСОК (одна кнопка; держать/отпустить по таймингу)
#   Shift+лево/право — КРОССОВЕР (финт)        Shift+вверх — СПИН/проход
#   Shift+вниз  — СТЭП-БЭК                       SPACE у кольца — ДАНК
#   K — пас,  I — перехват,  Q — сменить игрока,  SPACE (шакала полна) — супер-бросок
extends Node3D

const HOOP := Vector3(0.0, 3.05, -8.0)
const ARC := 6.75
const SHOT_RANGE := 11.0
const SHOT_CLOCK := 12.0      # официальный формат FIBA 3x3 — 12 секунд на атаку
const GAME_CLOCK := 300.0
const WIN_SCORE := 21
const STEAL_RADIUS := 1.9     # рабочий радиус перехвата, м (1.5–2.0)
const STEAL_COOLDOWN := 0.8   # задержка между попытками отбора (анти-спам)
const PASS_INTERCEPT_AUTO := 1.2   # радиус авто-перехвата на линии паса, м
const PASS_INTERCEPT_MANUAL := 2.0 # радиус перехвата летящего паса по клавише F, м
const CLEAR_DIST := 7.0       # линия вывода мяча за дугу, м (≈ радиус дуги 6.75)
const DEEP_THREE := 9.0       # дистанция «запредельного» 3-очкового (для реплея)
const REPLAY_MAX_FRAMES := 60 # ~2 c записи (при 30 fps)
const REPLAY_RECORD_DT := 1.0 / 30.0
const REPLAY_SLOW := 0.6      # множитель скорости повтора (slow-mo)

var rng := RandomNumberGenerator.new()
var ball: Ball3D
var players: Array[Player3D] = []
var teams: Array[Team3] = []
var referee := Referee.new()

var possession_side: int = 0
var shot_clock: float = SHOT_CLOCK
var game_clock: float = GAME_CLOCK
var resolving: bool = false
var game_over: bool = false
var paused: bool = false

var controlled: Player3D = null
var defend_index: int = 0

var charging: bool = false
var charge_t: float = 0.0
var charge_dir: float = 1.0
var meter_hold: float = 0.0
var ai_think: Dictionary = {}
var steal_hint: MeshInstance3D = null # маркер открытого окна перехвата
var is_ball_cleared: bool = true      # правило стритбола: мяч выведен за дугу?
var _replay: Array = []               # кольцевой буфер кадров для повторов
var _replay_acc: float = 0.0
var _replaying: bool = false
var audio: AudioManager = null
var bleachers: Bleachers3D = null
var clouds: Clouds3D = null

@onready var cam: CameraController3D = $Camera3D
@onready var hud: CanvasLayer = $HUD
@onready var court: Court3D = $Court


func _ready() -> void:
	rng.randomize()
	_setup_environment()
	audio = AudioManager.new()
	audio.name = "AudioManager"
	add_child(audio)
	bleachers = Bleachers3D.new()
	bleachers.name = "Bleachers"
	add_child(bleachers)
	clouds = Clouds3D.new()
	clouds.name = "Clouds"
	add_child(clouds)
	_build_teams()
	ball = Ball3D.new()
	ball.name = "Ball"
	ball.on_bounce = func() -> void:
		if audio != null:
			audio.play_bounce()
	add_child(ball)
	_make_steal_hint()
	possession_side = 0
	_reset_positions()
	_assign_control_force()
	hud.setup(teams[0].team_name, teams[1].team_name)


func _setup_environment() -> void:
	# Яркое летнее солнечное небо (ProceduralSkyMaterial с голубым зенитом,
	# тёплым золотистым горизонтом и солнечным диском).
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.14, 0.46, 0.88)
	sky_mat.sky_horizon_color = Color(0.62, 0.82, 0.98)
	sky_mat.ground_horizon_color = Color(0.58, 0.72, 0.86)
	sky_mat.ground_bottom_color = Color(0.18, 0.17, 0.16)
	sky_mat.sun_angle_max = 28.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.ambient_light_color = Color(1.0, 0.94, 0.84)
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# Лёгкое солнечное свечение (Glow / Bloom)
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.18
	env.fog_enabled = true
	env.fog_light_color = Color(0.98, 0.88, 0.72)
	env.fog_density = 0.0025
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Яркое летнее солнце с мягкими тенями от игроков и кольца (shadow_blur).
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -32, 0)
	light.light_color = Color(1.0, 0.93, 0.78)
	light.light_energy = 1.45
	light.shadow_enabled = true
	light.shadow_blur = 2.2
	add_child(light)


func _build_teams() -> void:
	var blue := Team3.new()
	blue.side = 0
	blue.team_name = "УЛИЦА (ты)"
	var red := Team3.new()
	red.side = 1
	red.team_name = "СОПЕРНИКИ"
	teams = [blue, red]

	var blue_stats: Array[PlayerStats] = [
		_make_stats("Ты", 1, 76, 82, 68, 62, 74, 66, 72, 60, 78, 82),
		_make_stats("Зуко", 7, 72, 68, 74, 66, 78, 68, 62, 62, 70, 64),
		_make_stats("Тигр", 23, 68, 60, 62, 70, 76, 72, 58, 74, 78, 56),
	]
	var red_stats: Array[PlayerStats] = [
		_make_stats("Кобра", 3, 74, 74, 70, 64, 74, 70, 74, 62, 66, 74),
		_make_stats("Стена", 11, 66, 58, 58, 72, 70, 78, 60, 76, 62, 50),
		_make_stats("Снайпер", 30, 70, 66, 78, 58, 70, 62, 70, 56, 60, 72),
	]
	for s in blue_stats:
		_add_player(blue, _instance_player(s, 0))
	for s in red_stats:
		_add_player(red, _instance_player(s, 1))


func _add_player(team: Team3, p: Player3D) -> void:
	team.players.append(p)


func _make_stats(p_name: String, num: int, spd: float, hnd: float, ins: float, out: float, fin: float, dfn: float, stl: float, blk: float, strg: float, fls: float) -> PlayerStats:
	var s := PlayerStats.new()
	s.display_name = p_name
	s.number = num
	s.speed = spd
	s.handles = hnd
	s.shooting_inside = ins
	s.shooting_outside = out
	s.finishing = fin
	s.defense = dfn
	s.steals = stl
	s.blocks = blk
	s.strength = strg
	s.flashiness = fls
	return s


func _instance_player(stats: PlayerStats, side: int) -> Player3D:
	var p := Player3D.new()
	add_child(p)
	p.setup(stats, side)
	p.reaction_delay = rng.randf_range(0.2, 0.4)   # задержка реакции бота
	p.attributes = _make_attributes(stats)         # RPG-характеристики и бейджи
	players.append(p)
	ai_think[p] = rng.randf_range(0.5, 1.2)
	return p


# ------------------------------------------------------------------ цикл
func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		paused = not paused
		hud.set_paused(paused)
	if paused:
		return
	if _replaying:
		# Во время повтора мир «заморожен», обновляем только камеру и HUD.
		_update_camera(delta)
		_update_hud()
		return
	if game_over:
		if Input.is_action_just_pressed("shoot"):
			get_tree().reload_current_scene()
		return

	meter_hold = maxf(0.0, meter_hold - delta)
	_update_charge(delta)
	_update_clocks(delta)
	_update_human(delta)
	_update_ai(delta)
	_check_pass_interception()
	_update_ball_pickup()
	_check_cleared()
	_update_respect(delta)
	_update_camera(delta)
	_update_steal_hint()
	_update_player_indicators()
	_update_hud()


# Запись последних секунд игры в кольцевой буфер (для системы повторов).
func _physics_process(_delta: float) -> void:
	if _replaying or paused or game_over:
		return
	_replay_acc += _delta
	if _replay_acc < REPLAY_RECORD_DT:
		return
	_replay_acc = 0.0
	_record_frame()


func _update_clocks(delta: float) -> void:
	if resolving or ball.state == Ball3D.State.FLIGHT or ball.state == Ball3D.State.PASSING:
		return
	game_clock -= delta
	shot_clock -= delta
	if shot_clock <= 0.0:
		_toast("Потеря по шот-клоку!", Color(1, 0.7, 0.3))
		_set_possession(1 - possession_side)
	if game_clock <= 0.0:
		_end_game()


func _update_camera(delta: float) -> void:
	# Фаза определяется тем, у кого мяч. Камера всегда ЗА спиной «своего» игрока
	# (в защите — за защитником) и смотрит в сторону кольца, так что видны и
	# нападающие соперники, и кольцо. Переключение плавное (lerp + slerp).
	var defending: bool = possession_side != 0
	var handler: Player3D = teams[possession_side].ball_handler()
	var fallback: Vector3 = handler.position if handler != null else Vector3.ZERO
	var focus: Vector3 = controlled.position if controlled != null else fallback

	var side: float = 0.0
	if defending and controlled != null and handler != null:
		side = clampf((controlled.position.x - handler.position.x) * 0.6, -2.5, 2.5)

	cam.update_camera(delta, defending, focus, HOOP, side)


# ------------------------------------------------------------------ ввод / комбо
func _update_human(_delta: float) -> void:
	if possession_side == 0:
		var h: Player3D = teams[0].ball_handler()
		if h:
			controlled = h
	if controlled == null:
		return

	var ix: float = Input.get_axis("move_left", "move_right")
	var iz: float = Input.get_axis("move_up", "move_down")
	controlled.desired_dir = Vector3(ix, 0, iz)
	# Shift — бег (спринт). Короткий тап стрелки при зажатом Shift по-прежнему = финт.
	controlled.sprinting = Input.is_action_pressed("modifier") and Vector2(ix, iz).length() > 0.1

	if controlled.has_ball:
		# ФИНТЫ — комбинация Shift + направление
		if Input.is_action_pressed("modifier") and not resolving:
			if Input.is_action_just_pressed("move_left"):
				_trick("left")
			elif Input.is_action_just_pressed("move_right"):
				_trick("right")
			elif Input.is_action_just_pressed("move_up"):
				_trick("spin")
			elif Input.is_action_just_pressed("move_down"):
				_trick("stepback")
		# БРОСОК — одна кнопка
		if Input.is_action_just_pressed("shoot"):
			_start_charge()
		if Input.is_action_just_released("shoot") and charging:
			_release_shot(false)
		# ДАНК — комбинация: SPACE (+ J) вблизи кольца
		if Input.is_action_just_pressed("super"):
			_space_action()
		if Input.is_action_just_pressed("pass"):
			_pass(controlled)
	else:
		charging = false
		if Input.is_action_just_pressed("steal"):
			_attempt_steal(controlled)
		if Input.is_action_just_pressed("screen"):
			_call_screen(controlled)
		if Input.is_action_just_pressed("switch"):
			_cycle_defender()


func _start_charge() -> void:
	if resolving or game_over:
		return
	if not is_ball_cleared:
		_toast("Сначала выведи мяч за дугу!", Color(1, 0.8, 0.4))
		return
	charging = true
	charge_t = 0.0
	charge_dir = 1.0


func _update_charge(delta: float) -> void:
	if not charging:
		return
	charge_t += (delta / 0.7) * charge_dir
	if charge_t >= 1.0:
		charge_t = 1.0
		charge_dir = -1.0
	elif charge_t <= 0.0:
		charge_t = 0.0
		charge_dir = 1.0


func _timing_quality() -> float:
	return clampf(1.0 - absf(charge_t - 0.9) / 0.4, 0.0, 1.0)


func _release_shot(is_super: bool) -> void:
	charging = false
	meter_hold = 0.45
	if controlled == null or not controlled.has_ball:
		return
	_shoot(controlled, _timing_quality(), is_super)


func _space_action() -> void:
	if controlled == null or not controlled.has_ball:
		return
	if not is_ball_cleared:
		_toast("Сначала выведи мяч за дугу!", Color(1, 0.8, 0.4))
		return
	if _ground_dist(controlled.position, HOOP) < 2.6:
		_dunk(controlled)
	elif teams[0].respect.super_active:
		_shoot(controlled, 1.0, true)
	elif teams[0].respect.is_full():
		teams[0].respect.activate_super()
		_toast_event("super")
		_toast("УВАЖЕНИЕ УЛИЦ! Супер-режим!", Color(1, 0.9, 0.3))
	else:
		_toast("Ближе к кольцу для данка", Color(1, 0.8, 0.4))


# ------------------------------------------------------------------ бросок
func _shoot(shooter: Player3D, timing: float, is_super: bool) -> void:
	if resolving or not is_ball_cleared:
		return
	var dist: float = _ground_dist(shooter.position, HOOP)
	var contested: float = _contest(shooter)
	var sup: bool = is_super or teams[shooter.side].respect.super_active
	# Бейджи и усталость дают поправку к шансу броска (Limitless Range и т.п.).
	var bonus: float = 0.0
	if shooter.attributes != null:
		bonus = shooter.attributes.shot_bonus(dist, ARC, shooter.stamina)
	var res: Dictionary = ShotSystem.resolve(shooter.stats, dist, contested, timing, sup, rng, ARC, SHOT_RANGE, bonus)
	resolving = true
	shooter.set_pose("shoot", 0.5)
	var dur: float = clampf(dist / 9.0, 0.5, 1.1)
	ball.launch(shooter.hand_position(), HOOP, dur, 1.3, _on_shot_arrive.bind(res, shooter))


func _on_shot_arrive(res: Dictionary, shooter: Player3D) -> void:
	if res.made:
		if audio != null:
			audio.play_swish()
		if bleachers != null:
			bleachers.cheer_crowd()
		teams[shooter.side].score += res.points
		teams[shooter.side].respect.add(16.0 if res.points == 2 else 9.0)
		_toast_event("made_three" if res.points == 2 else "made_close")
		_toast("%s  +%d" % [shooter.stats.display_name, res.points], Color(0.5, 1, 0.6))
		_check_win()
		if not game_over:
			await get_tree().create_timer(0.7).timeout
			if res.points == 2 and _ground_dist(shooter.position, HOOP) > DEEP_THREE:
				await _run_replay()          # повтор «запредельного» 3-очкового
			_set_possession(1 - shooter.side)
	else:
		_toast_event("miss")
		ball.bounce_off_rim(HOOP, rng)
		resolving = false


func _dunk(shooter: Player3D) -> void:
	if resolving or not is_ball_cleared:
		return
	resolving = true
	shooter.set_pose("dunk", 0.9)
	shooter.start_jump(6.0)
	ball.launch(shooter.hand_position(), HOOP + Vector3(0, -0.15, 0), 0.4, 0.7, _on_dunk_arrive.bind(shooter))


func _on_dunk_arrive(shooter: Player3D) -> void:
	teams[shooter.side].score += 2
	teams[shooter.side].respect.add(32.0)
	if bleachers != null:
		bleachers.cheer_crowd()
	_toast_event("dunk")
	_toast("%s  ДАНК! +2" % shooter.stats.display_name, Color(1, 0.85, 0.4))
	# Game Feel: freeze-frame (hitstop) + наезд камеры + тряска add_trauma + звук + VFX от щита.
	_hitstop(0.05, 0.15)
	cam.zoom_punch(20.0)
	cam.add_trauma(0.9)
	if audio != null:
		audio.play_dunk()
	_spawn_dunk_particles()
	_check_win()
	if not game_over:
		await get_tree().create_timer(0.5, true, false, true).timeout
		await _run_replay()          # эпичный повтор данка
		_set_possession(1 - shooter.side)


func _contest(p: Player3D) -> float:
	var c: float = 0.0
	for o in players:
		if o.side == p.side:
			continue
		var d: float = _ground_dist(o.position, p.position)
		if d < 3.5:
			c = maxf(c, clampf(1.0 - d / 3.5, 0.0, 1.0))
	return c


# ------------------------------------------------------------------ пас и перехват паса
func _pass(passer: Player3D) -> void:
	if resolving or not passer.has_ball:
		return
	var mate: Player3D = _best_pass_target(passer)
	if mate == null:
		return
	resolving = true
	ball.launch_pass(passer.hand_position(), mate, passer.side, _on_pass_arrive.bind(mate))


# Проверка перехвата во время полёта паса (ball.state == PASSING):
# если любой защитник противоположной команды оказался на линии паса (< 1.2 м от мяча),
# мяч автоматически перехватывается.
func _check_pass_interception() -> void:
	if ball.state != Ball3D.State.PASSING:
		return
	for p in players:
		if p.side == ball.pass_sender_side or p.is_stunned():
			continue
		if _ground_dist(p.position, ball.global_position) < PASS_INTERCEPT_AUTO:
			_intercept_pass(p)
			return


# Выполняет перехват летящего паса: привязывает мяч к рукам защитника,
# меняет фазу игры на атаку его команды и выводит надпись «ПЕРЕХВАТ!».
func _intercept_pass(defender: Player3D) -> void:
	defender.set_pose("reach", 0.35)
	if audio != null:
		audio.play_steal()
	cam.add_trauma(0.45)
	ball.attach_to(defender)
	shot_clock = SHOT_CLOCK
	resolving = false
	charging = false
	meter_hold = 0.0
	if defender.side != possession_side:
		possession_side = defender.side
		_rebuild_matchups()
	is_ball_cleared = _is_beyond_arc(defender.position)
	_assign_control_force()
	teams[defender.side].respect.add(18.0)
	_toast("ПЕРЕХВАТ!", Color(0.4, 1.0, 0.7))


func _best_pass_target(passer: Player3D) -> Player3D:
	var mate: Player3D = null
	var best: float = -1e9
	var look_dir: Vector3 = Vector3(passer.desired_dir.x, 0.0, passer.desired_dir.z)
	if look_dir.length() < 0.1:
		look_dir = Vector3(sin(passer.rotation.y), 0.0, cos(passer.rotation.y))
	else:
		look_dir = look_dir.normalized()
	for p in teams[passer.side].players:
		if p == passer:
			continue
		var to_mate: Vector3 = Vector3(p.position.x - passer.position.x, 0.0, p.position.z - passer.position.z)
		var dist: float = maxf(to_mate.length(), 0.01)
		var align: float = look_dir.dot(to_mate / dist) # приоритет по направлению взгляда/движения
		var opp: Player3D = _nearest_opponent(p)
		var openness: float = 6.0
		if opp:
			openness = minf(_ground_dist(p.position, opp.position), 6.0)
		var score: float = align * 2.5 + openness * 0.45 - dist * 0.18
		if score > best:
			best = score
			mate = p
	return mate


func _on_pass_arrive(mate: Player3D) -> void:
	var opp: Player3D = _nearest_opponent(mate)
	if opp and _ground_dist(opp.position, mate.position) < 1.4:
		if rng.randf() < opp.stats.steals / 240.0:
			_toast_event("steal")
			_steal_ball(opp, mate)   # перехват паса без перезагрузки позиций (контратака)
			return
	ball.attach_to(mate)
	resolving = false


# ------------------------------------------------------------------ финты
func _trick(kind: String) -> void:
	_do_trick(controlled, kind)


# Общий вход для финта: используется и игроком, и AI.
func _do_trick(handler: Player3D, kind: String) -> void:
	if resolving or handler == null or not handler.has_ball:
		return
	var defender: Player3D = _nearest_opponent(handler)
	if defender == null:
		return
	var dist_m: float = _ground_dist(handler.position, defender.position)
	var toward: Vector3 = _toward_hoop(handler)
	var move: int = DribbleSystem.Move.CROSSOVER
	var pushdir: Vector3 = toward
	match kind:
		"left":
			move = DribbleSystem.Move.CROSSOVER
			pushdir = Vector3(-1, 0, 0)
		"right":
			move = DribbleSystem.Move.CROSSOVER
			pushdir = Vector3(1, 0, 0)
		"spin":
			move = DribbleSystem.Move.SPIN
			pushdir = toward
		"stepback":
			move = DribbleSystem.Move.STEP_BACK
			pushdir = -toward
	# дистанцию переводим в шкалу DribbleSystem (~170 единиц порядка 4 м)
	var atk_bonus: float = 0.0
	if handler.attributes != null and handler.attributes.has_badge(PlayerAttributes.Badge.ANKLE_BREAKER):
		atk_bonus = 8.0   # бейдж Ankle Breaker повышает шанс сбить защитника
	var res: Dictionary = DribbleSystem.resolve(handler.stats, defender.stats, move, dist_m * 40.0, rng, atk_bonus)
	_apply_trick(handler, defender, res, pushdir)


func _apply_trick(handler: Player3D, defender: Player3D, res: Dictionary, pushdir: Vector3) -> void:
	if res.success:
		var push: Vector3 = pushdir.normalized() * (res.push * 0.012) - _toward_hoop(handler) * (res.back * 0.012)
		handler.position.x = clampf(handler.position.x + push.x, -7.0, 7.0)
		handler.position.z = clampf(handler.position.z + push.z, -8.0, 7.5)
		defender.stun = maxf(defender.stun, res.defender_stun)
		teams[handler.side].respect.add(res.respect)
		if res.ankle_broken:
			_toast_event("ankle_break")
		_toast(res.text, Color(0.55, 1, 0.65))
	else:
		if res.turnover:
			_toast_event("turnover")
			_steal_ball(defender, handler)
		else:
			_toast(res.text, Color(0.85, 0.85, 0.85))


# ------------------------------------------------------------------ защита
func _attempt_steal(defender: Player3D) -> void:
	# Кулдаун персональный (у каждого игрока свой), чтобы спам не был бесплатным.
	if defender == null or defender.is_stunned() or defender.steal_cd > 0.0:
		return
	# Перехват летящего паса по нажатию [F] в радиусе 2.0 м от мяча.
	if ball.state == Ball3D.State.PASSING and defender.side != ball.pass_sender_side:
		if _ground_dist(defender.position, ball.global_position) <= PASS_INTERCEPT_MANUAL:
			defender.steal_cd = STEAL_COOLDOWN
			_intercept_pass(defender)
			return
	var handler: Player3D = teams[possession_side].ball_handler()
	if handler == null or handler.side == defender.side:
		return

	var dist: float = _ground_dist(defender.position, handler.position)
	defender.steal_cd = STEAL_COOLDOWN
	defender.set_pose("reach", 0.3)   # выпад рукой

	# Слишком далеко — приём не срабатывает (радиус 1.5–2.0 м).
	if dist > STEAL_RADIUS:
		if defender == controlled:
			_toast("Далеко для перехвата (%.1f м)" % dist, Color(0.85, 0.85, 0.9))
		return

	# Шанс перехвата: близость + навык защиты + слабые руки соперника + тайминг окна.
	var dist_factor: float = clampf(1.0 - (dist - 0.4) / (STEAL_RADIUS - 0.4), 0.0, 1.0)
	var base: float = 0.22 + defender.stats.steals / 100.0 * 0.40 + (1.0 - handler.stats.handles / 100.0) * 0.22
	var timing_bonus: float = 0.30 if _steal_window_open() else 0.0
	var chance: float = clampf(base * (0.55 + 0.45 * dist_factor) + timing_bonus, 0.03, 0.95)

	# Сначала бросок на перехват — даже вплотную есть шанс отобрать мяч.
	if rng.randf() < chance:
		_steal_ball(defender, handler)
		_toast_event("steal")
		var perfect: String = " — идеальный тайминг!" if timing_bonus > 0.0 else ""
		_toast("%s: ПЕРЕХВАТ!%s" % [defender.stats.display_name, perfect], Color(0.6, 1, 0.7))
		return

	# Неудачный выпад — защитник теряет равновесие; грубый контакт = возможный фол
	# (уличный судья иногда его «не видит»).
	var contact: float = clampf(1.0 - dist / STEAL_RADIUS, 0.0, 1.0) * 0.8
	var adj: Dictionary = referee.adjudicate(contact, defender.stats, handler.stats, rng)
	defender.stun = maxf(defender.stun, 0.3)
	if adj.is_foul and adj.called:
		_toast_event("foul_called")
		_toast(adj.text, Color(1, 0.8, 0.3))
	elif adj.is_foul and not adj.called:
		_toast_event("foul_uncalled")
		_toast(adj.text, Color(1, 0.6, 0.2))
	elif defender == controlled:
		_toast("Мимо! Не тот тайминг.", Color(0.85, 0.85, 0.9))


func _call_screen(p: Player3D) -> void:
	var handler: Player3D = teams[possession_side].ball_handler()
	if handler == null or handler.side != p.side:
		return
	var defender: Player3D = _defender_of(handler)
	if defender == null:
		return
	var mate: Player3D = null
	var bd: float = 1e9
	for m in teams[p.side].players:
		if m == handler or m == p:
			continue
		var d: float = _ground_dist(m.position, defender.position)
		if d < bd:
			bd = d
			mate = m
	if mate:
		mate.screen_target = defender
		mate.screen_timer = 1.6                 # длительность заслона
		# Решение Roll (под кольцо) / Pop (за дугу) по характеристикам бота.
		mate.roll_mode = 1 if (mate.attributes != null and mate.attributes.prefers_roll()) else 2
		mate.screen_roll_timer = 3.0
		_toast("Заслон! (%s)" % ("Roll" if mate.roll_mode == 1 else "Pop"), Color(0.7, 0.9, 1))


# ------------------------------------------------------------------ AI
func _update_ai(delta: float) -> void:
	var offense: Team3 = teams[possession_side]
	var handler: Player3D = offense.ball_handler()
	for p in players:
		if p == controlled:
			continue
		if ball.state == Ball3D.State.LOOSE:
			_steer(p, ball.global_position - p.position)
			continue
		if p.side == possession_side:
			_ai_offense(p, handler, delta)
		else:
			_ai_defense(p, handler, delta)


func _ai_offense(p: Player3D, handler: Player3D, delta: float) -> void:
	# 1) Ставим заслон на защитнике игрока с мячом.
	if p.screen_target != null and p.screen_timer > 0.0:
		var def: Player3D = p.screen_target
		_steer(p, def.position - p.position)
		if _ground_dist(p.position, def.position) < 0.6:
			def.stun = maxf(def.stun, 0.2)
		return
	# 2) После заслона — Roll (врыв под кольцо) или Pop (отход за дугу).
	if p.roll_mode != 0:
		p.screen_roll_timer -= delta
		var dest: Vector3
		if p.roll_mode == 1:
			dest = Vector3(HOOP.x, 0.0, HOOP.z + 2.0)                     # врыв под кольцо
		else:
			dest = Vector3(p.position.x, 0.0, HOOP.z + CLEAR_DIST + 1.0)  # отход за дугу
		_steer(p, dest - p.position)
		if p.screen_roll_timer <= 0.0:
			p.roll_mode = 0
		return
	if p == handler:
		_ai_handler(p, delta)
		return
	var spot: Vector3 = _spacing_spot(p)
	_steer(p, spot - p.position)


func _spacing_spot(p: Player3D) -> Vector3:
	var idx: int = teams[p.side].players.find(p)
	var t: float = Time.get_ticks_msec() / 1000.0 + idx * 2.0
	var base: Vector3 = Vector3(-4.5, 0, 1.5) if idx % 2 == 1 else Vector3(4.5, 0, 1.5)
	base += Vector3(sin(t * 0.6) * 1.0, 0, cos(t * 0.5) * 0.8)
	return base


func _ai_handler(h: Player3D, delta: float) -> void:
	var reacting := _tick_pending(h, delta)

	# ПРАВИЛО СТРИТБОЛА: пока мяч не выведен за дугу — НЕ атакуем кольцо.
	# Бот ведёт мяч от кольца или отдаёт пас партнёру, уже стоящему за дугой.
	if not is_ball_cleared:
		var outlet: Player3D = _mate_beyond_arc(h)
		if not reacting and outlet != null and rng.randf() < 0.03:
			_schedule(h, "pass")
		_steer(h, -_toward_hoop(h) * 0.9)
		return

	# 1) Реакция: пока «думаем» над решением — двигаемся к кольцу, но не меняем план.
	if reacting:
		_steer(h, _toward_hoop(h) * 0.4)
		return

	# 2) Постоянно оцениваем защитника и расстояние до кольца.
	var defender: Player3D = _nearest_opponent(h)
	var def_dist: float = 999.0
	if defender != null:
		def_dist = _ground_dist(h.position, defender.position)
	var dist: float = _ground_dist(h.position, HOOP)
	var contested: float = _contest(h)

	# 3) Движение: идём к кольцу, но объезжаем защитника по дуге.
	_steer(h, _attack_move_dir(h, defender, def_dist))

	# 4) Решение принимается по таймеру, а исполняется с задержкой реакции (_schedule).
	ai_think[h] = float(ai_think.get(h, 1.0)) - delta
	if ai_think[h] <= 0.0:
		ai_think[h] = rng.randf_range(0.45, 0.9)
		_ai_handler_decide(h, dist, contested, def_dist)


func _ai_handler_decide(h: Player3D, dist: float, contested: float, def_dist: float) -> void:
	if resolving:
		return
	# Под кольцом и свободен — данк.
	if dist < 2.6 and contested < 0.55 and rng.randf() < 0.55:
		_schedule(h, "dunk")
		return
	# Защитник слишком близко — просим заслон, пасуем открытому или делаем кроссовер.
	if def_dist < 2.0:
		var mate: Player3D = _best_pass_target(h)
		if mate != null and _is_open(mate) and rng.randf() < 0.45:
			_schedule(h, "pass")
			return
		if rng.randf() < 0.3:
			_call_screen(h)          # заслон (Pick & Roll/Pop)
			return
		_schedule(h, "trick", rng.randi_range(0, 2))
		return
	# Свободен на дистанции — бросок.
	if dist < 8.0 and contested < 0.45 and rng.randf() < 0.65:
		_schedule(h, "shoot")
		return
	# Иначе ищем открытого партнёра.
	if rng.randf() < 0.25:
		_schedule(h, "pass")


# Куда двигаться обработчику: к кольцу, а при близком защитнике — по дуге в обход.
func _attack_move_dir(h: Player3D, defender: Player3D, def_dist: float) -> Vector3:
	var toward: Vector3 = _toward_hoop(h)
	if defender == null or def_dist > 2.2:
		return toward
	var lateral := Vector3(-toward.z, 0, toward.x)
	var to_def := Vector3(defender.position.x - h.position.x, 0, defender.position.z - h.position.z)
	var side: float = 1.0 if lateral.dot(to_def) < 0.0 else -1.0
	return (toward * 0.6 + lateral * side * 0.9).normalized()


# Открыт ли игрок: ближайший соперник не ближе ~2.4 м.
func _is_open(p: Player3D) -> bool:
	var opp: Player3D = _nearest_opponent(p)
	return opp == null or _ground_dist(opp.position, p.position) > 2.4


const SEP_RADIUS := 1.05   # радиус локального расталкивания игроков


# Локальное избегание: расталкиваем игроков, стоящих слишком близко (толпа),
# чтобы боты не врезались лбами и не «залипали» друг в друге.
func _separation(p: Player3D) -> Vector3:
	var v := Vector3.ZERO
	for o in players:
		if o == p:
			continue
		var d := Vector3(p.position.x - o.position.x, 0.0, p.position.z - o.position.z)
		var dist := d.length()
		if dist < 0.001:
			d = Vector3(randf() - 0.5, 0.0, randf() - 0.5)
			dist = d.length()
			if dist < 0.001:
				continue
		if dist < SEP_RADIUS:
			v += d.normalized() * (1.0 - dist / SEP_RADIUS)
	return v


# Задать направление AI с учётом избегания, сохраняя исходную «магнитуду»
# (нужна для плавного торможения у цели).
func _steer(p: Player3D, dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	p.sprinting = flat.length() > 3.0     # AI бежит, если цель далеко
	var mag: float = minf(flat.length(), 1.0)
	if mag < 0.05:
		p.desired_dir = Vector3.ZERO
		return
	var blended: Vector3 = flat.normalized() + _separation(p) * 0.9
	if blended.length() < 0.001:
		p.desired_dir = flat.normalized() * mag
	else:
		p.desired_dir = blended.normalized() * mag


func _ai_defense(p: Player3D, handler: Player3D, delta: float) -> void:
	if handler == null:
		return
	var on_ball: Player3D = _defender_of(handler)
	if p == on_ball:
		_ai_on_ball(p, handler, delta)
	else:
		_ai_off_ball(p)


# Персональная опека: держим дистанцию 1.5–2.5 м, преграждаем путь к кольцу,
# следим с задержкой реакции и автоматически выбиваем мяч при долгом контакте.
func _ai_on_ball(p: Player3D, handler: Player3D, delta: float) -> void:
	_tick_pending(p, delta)   # исполнить отложенный перехват по истечении реакции
	# Запаздывающее слежение: обновляем цель не каждый кадр, а раз в reaction_delay.
	p.track_timer -= delta
	if p.track_timer <= 0.0:
		p.track_timer = p.reaction_delay
		p.tracked_pos = handler.position

	# Встаём на линии кольцо—обработчик, отступая к кольцу на ~1.9 м (перекрываем путь).
	var to_hoop := Vector3(HOOP.x - p.tracked_pos.x, 0, HOOP.z - p.tracked_pos.z)
	var guard: Vector3 = p.tracked_pos + to_hoop.normalized() * 1.9
	_steer(p, guard - p.position)

	# Если игрок стоит вплотную слишком долго — пытаемся выбить мяч (с реакцией).
	var d: float = _ground_dist(p.position, handler.position)
	if d < 1.5:
		p.contact_timer += delta
	else:
		p.contact_timer = maxf(0.0, p.contact_timer - delta * 2.0)
	if p.contact_timer > 0.8 and p.steal_cd <= 0.0 and p.pending_action == "":
		p.contact_timer = 0.0
		_schedule(p, "steal")


# Опека игрока без мяча: держимся между ним и кольцом на ~2 м.
func _ai_off_ball(p: Player3D) -> void:
	var man: Player3D = p.mark
	if man == null:
		_steer(p, _toward_hoop(p))
		return
	var to_hoop := Vector3(HOOP.x - man.position.x, 0, HOOP.z - man.position.z)
	var guard: Vector3 = man.position + to_hoop.normalized() * 2.0
	_steer(p, guard - p.position)


# --- Отложенные решения AI (эмуляция человеческой задержки реакции) ---
func _schedule(p: Player3D, action: String, arg: int = 0) -> void:
	p.pending_action = action
	p.pending_arg = arg
	p.pending_timer = p.reaction_delay


func _tick_pending(p: Player3D, delta: float) -> bool:
	if p.pending_action == "":
		return false
	p.pending_timer -= delta
	if p.pending_timer <= 0.0:
		var action: String = p.pending_action
		var arg: int = p.pending_arg
		p.pending_action = ""
		_execute_action(p, action, arg)
	return true


func _execute_action(p: Player3D, action: String, arg: int) -> void:
	if not p.has_ball and action != "steal":
		return
	match action:
		"shoot":
			_shoot(p, rng.randf_range(0.62, 0.96), false)
		"dunk":
			_dunk(p)
		"pass":
			_pass(p)
		"trick":
			var kinds: Array[String] = ["left", "right", "spin"]
			_do_trick(p, kinds[clampi(arg, 0, 2)])
		"steal":
			_attempt_steal(p)


func _defender_of(man: Player3D) -> Player3D:
	for p in players:
		if p.side != man.side and p.mark == man:
			return p
	return null


func _nearest_opponent(p: Player3D) -> Player3D:
	var best: Player3D = null
	var bd: float = 1e9
	for o in players:
		if o.side == p.side:
			continue
		var d: float = _ground_dist(o.position, p.position)
		if d < bd:
			bd = d
			best = o
	return best


# ------------------------------------------------------------------ подбор/владение
func _update_ball_pickup() -> void:
	if ball.state != Ball3D.State.LOOSE:
		return
	var best: Player3D = null
	var bd: float = 2.2
	for p in players:
		if p.is_stunned():
			continue
		var d: float = _ground_dist(p.position, ball.global_position)
		if d < bd:
			bd = d
			best = p
	if best == null:
		return
	_give_ball_to(best)


func _set_possession(side: int) -> void:
	possession_side = side
	shot_clock = SHOT_CLOCK
	resolving = false
	charging = false
	is_ball_cleared = true          # после перезагрузки позиций атака разрешена сразу
	_reset_positions()
	_assign_control_force()


func _rebuild_matchups() -> void:
	var offense: Team3 = teams[possession_side]
	var defense: Team3 = teams[1 - possession_side]
	for i in defense.players.size():
		defense.players[i].mark = offense.players[i]
		defense.players[i].screen_target = null


func _reset_positions() -> void:
	var offense: Team3 = teams[possession_side]
	var defense: Team3 = teams[1 - possession_side]
	var off_spots: Array[Vector3] = [Vector3(0, 0, 1.5), Vector3(-4.0, 0, 3.0), Vector3(4.0, 0, 3.0)]
	var def_spots: Array[Vector3] = [Vector3(0, 0, -1.5), Vector3(-3.0, 0, 0.5), Vector3(3.0, 0, 0.5)]
	for i in offense.players.size():
		offense.players[i].position = off_spots[i]
		offense.players[i].velocity = Vector3.ZERO
		offense.players[i].stun = 0.0
		offense.players[i].tracked_pos = off_spots[i]
	for i in defense.players.size():
		defense.players[i].position = def_spots[i]
		defense.players[i].velocity = Vector3.ZERO
		defense.players[i].stun = 0.0
		defense.players[i].tracked_pos = def_spots[i]
	_rebuild_matchups()
	ball.attach_to(offense.players[0])


func _assign_control_force() -> void:
	if possession_side == 0:
		controlled = teams[0].ball_handler()
	else:
		controlled = _pick_defender()


func _pick_defender() -> Player3D:
	var handler: Player3D = teams[possession_side].ball_handler()
	var target: Vector3 = handler.position if handler else ball.global_position
	var best: Player3D = null
	var bd: float = 1e9
	for p in teams[0].players:
		var d: float = _ground_dist(p.position, target)
		if d < bd:
			bd = d
			best = p
	return best


func _cycle_defender() -> void:
	var list: Array[Player3D] = teams[0].players
	defend_index = (defend_index + 1) % list.size()
	controlled = list[defend_index]


# ------------------------------------------------------------------ уважение/итоги
func _update_respect(delta: float) -> void:
	for t in teams:
		if t.respect.update(delta):
			_toast("Супер-режим закончился.", Color(0.9, 0.9, 0.6))


func _check_win() -> void:
	if teams[0].score >= WIN_SCORE or teams[1].score >= WIN_SCORE:
		_end_game()


func _end_game() -> void:
	if game_over:
		return
	game_over = true
	resolving = true
	var b: int = teams[0].score
	var r: int = teams[1].score
	var text: String = ("ПОБЕДА! %d : %d" % [b, r]) if b >= r else ("Поражение. %d : %d" % [b, r])
	hud.show_game_over("%s\n\n%s\n\n[J] — заново" % [text, TrashTalk.line("game_over", rng)])


# Обновляет 3D-кольцо под ногами текущего активного игрока и стрелку цели паса
# над тиммейтом, которому пойдёт передача.
func _update_player_indicators() -> void:
	var pass_target: Player3D = null
	if controlled != null and controlled.has_ball:
		pass_target = _best_pass_target(controlled)
	for p in players:
		p.set_active_indicator(p == controlled)
		p.set_pass_target_indicator(p == pass_target)


# ------------------------------------------------------------------ HUD
func _update_hud() -> void:
	hud.set_score(teams[0].score, teams[1].score)
	hud.set_clock(game_clock, shot_clock)
	hud.set_respect(teams[0].respect, teams[1].respect)
	hud.set_phase(possession_side != 0)
	hud.set_clear_hint(possession_side == 0 and not is_ball_cleared)
	if court != null:
		court.set_arc_cleared(is_ball_cleared)

	if controlled != null and cam != null and not cam.is_position_behind(controlled.global_position):
		var feet_screen: Vector2 = cam.unproject_position(controlled.global_position + Vector3(0.0, 0.05, 0.0))
		hud.set_stamina_bar(true, controlled.stamina, controlled.exhausted, feet_screen)
	else:
		hud.set_stamina_bar(false, 100.0, false, Vector2.ZERO)

	if charging or meter_hold > 0.0:
		var head_screen := Vector2(-1.0, -1.0)
		if controlled != null and cam != null and not cam.is_position_behind(controlled.global_position):
			head_screen = cam.unproject_position(controlled.global_position + Vector3(0.0, 2.15, 0.0))
		hud.set_shot_meter(true, charge_t, 0.9, 0.18, _timing_quality(), head_screen)
	else:
		hud.set_shot_meter(false, 0.0, 0.0, 0.0, 0.0)


func _toast(text: String, color: Color) -> void:
	hud.toast(text, color)


func _toast_event(event: String) -> void:
	var l: String = TrashTalk.line(event, rng)
	if l != "":
		hud.toast(l, Color(1.0, 0.95, 0.6))


# ------------------------------------------------------------------ утилиты
func _ground_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _toward_hoop(p: Player3D) -> Vector3:
	var v := Vector3(HOOP.x - p.position.x, 0, HOOP.z - p.position.z)
	if v.length() < 0.01:
		return Vector3(0, 0, -1)
	return v.normalized()


# --- правило стритбола: вывод мяча за дугу (check ball) ---

# Мяч считается выведенным, когда владеющий им игрок вышел за линию дуги.
func _check_cleared() -> void:
	if is_ball_cleared:
		return
	var handler: Player3D = teams[possession_side].ball_handler()
	if handler != null and _is_beyond_arc(handler.position):
		is_ball_cleared = true
		if possession_side == 0:
			_toast("Мяч выведен за дугу — атакуй!", Color(0.6, 0.9, 1))


func _is_beyond_arc(pos: Vector3) -> bool:
	return _ground_dist(pos, HOOP) > CLEAR_DIST


# Партнёр, уже стоящий за дугой (вариант вывода мяча пасом).
func _mate_beyond_arc(h: Player3D) -> Player3D:
	for m in teams[h.side].players:
		if m == h:
			continue
		if _is_beyond_arc(m.position):
			return m
	return null


# ------------------------------------------------------------------ RPG: бейджи
func _make_attributes(s: PlayerStats) -> PlayerAttributes:
	var a := PlayerAttributes.new()
	a.speed = s.speed
	a.dunk_power = s.finishing
	a.three_point_stat = s.shooting_outside
	a.defense = s.defense
	a.stamina = s.stamina_max
	# Бейджи выдаются по характеристикам игрока.
	if s.shooting_outside >= 70.0:
		a.add_badge(PlayerAttributes.Badge.LIMITLESS_RANGE)
	if s.handles >= 78.0:
		a.add_badge(PlayerAttributes.Badge.ANKLE_BREAKER)
	if s.finishing >= 74.0:
		a.add_badge(PlayerAttributes.Badge.FINISHER)
	if s.defense >= 72.0:
		a.add_badge(PlayerAttributes.Badge.LOCKDOWN)
	if s.flashiness >= 70.0:
		a.add_badge(PlayerAttributes.Badge.CLUTCH_SHOOTER)
	return a


# ------------------------------------------------------------------ Game Feel
# Кратковременная остановка времени (hitstop/impact). Таймер идёт в реальном
# времени (ignore_time_scale), поэтому пауза не «залипает».
func _hitstop(ts: float, duration: float) -> void:
	Engine.time_scale = ts
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0


# VFX-вспышка частиц у щита (GPU Particles 3D).
func _spawn_dunk_particles() -> void:
	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = 65.0
	mat.initial_velocity_min = 2.0
	mat.initial_velocity_max = 7.0
	mat.gravity = Vector3(0, -12.0, 0)
	mat.color = Color(1.0, 0.8, 0.3)
	var mesh := SphereMesh.new()
	mesh.radius = 0.07
	mesh.height = 0.14
	var p := GPUParticles3D.new()
	p.process_material = mat
	p.draw_pass_1 = mesh
	p.amount = 44
	p.lifetime = 0.8
	p.one_shot = true
	p.position = HOOP
	p.emitting = true
	add_child(p)
	get_tree().create_timer(1.5, true, false, true).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ Система повторов
func _record_frame() -> void:
	var frame: Array = []
	for p in players:
		frame.append([p.position, p.rotation.y])
	frame.append(ball.global_position)
	_replay.append(frame)
	if _replay.size() > REPLAY_MAX_FRAMES:
		_replay.pop_front()


func _apply_replay_frame(frame: Array) -> void:
	for i in players.size():
		var d: Array = frame[i]
		players[i].position = d[0]
		players[i].rotation.y = d[1]
	ball.global_position = frame[players.size()]


func _set_world_processing(on: bool) -> void:
	for p in players:
		p.set_physics_process(on)
	if ball != null:
		ball.set_process(on)


# Проигрывание повтора: мир замораживается, камера — broadcast, плашка REPLAY,
# slow-mo (Engine.time_scale). Возврат к обычной игре по завершении.
func _run_replay() -> void:
	if _replaying or _replay.size() < 20 or game_over:
		return
	_replaying = true
	resolving = true
	charging = false
	_set_world_processing(false)
	Engine.time_scale = REPLAY_SLOW
	hud.show_replay(true)
	cam.set_broadcast(true)

	var total: int = _replay.size()
	var play_len: float = total * REPLAY_RECORD_DT / REPLAY_SLOW
	var start: int = Time.get_ticks_msec()
	while true:
		var elapsed: float = (Time.get_ticks_msec() - start) / 1000.0
		if elapsed >= play_len:
			break
		var idx: int = clampi(int(elapsed / play_len * total), 0, total - 1)
		_apply_replay_frame(_replay[idx])
		await get_tree().process_frame

	cam.set_broadcast(false)
	hud.show_replay(false)
	Engine.time_scale = 1.0
	_set_world_processing(true)
	_replay.clear()
	_replaying = false
	resolving = false


# --- перехват и смена владельца ---

# Мяч переходит к перехватчику, потерявший на секунду оглушён (шанс на контратаку).
# Позиции НЕ сбрасываются — игра продолжается живьём.
func _steal_ball(thief: Player3D, victim: Player3D) -> void:
	if audio != null:
		audio.play_steal()
	cam.add_trauma(0.45)
	ball.attach_to(thief)
	shot_clock = SHOT_CLOCK
	resolving = false
	charging = false
	meter_hold = 0.0
	if victim != null:
		victim.stun = maxf(victim.stun, 1.0)
	if thief.side != possession_side:
		possession_side = thief.side
		_rebuild_matchups()
	# Перехват в живые ворота: если мяч отобран внутри дуги — его надо вывести.
	is_ball_cleared = _is_beyond_arc(thief.position)
	_assign_control_force()


# Подбор/передача без оглушения; позиции сохраняются (контратака возможна).
func _give_ball_to(winner: Player3D) -> void:
	ball.attach_to(winner)
	shot_clock = SHOT_CLOCK
	resolving = false
	if winner.side != possession_side:
		possession_side = winner.side
		_rebuild_matchups()
	# Подбор внутри дуги тоже требует вывода мяча за дугу.
	is_ball_cleared = _is_beyond_arc(winner.position)
	_assign_control_force()


# Окно перехвата: мяч «открыт», когда он у верхней точки дриблинга.
func _steal_window_open() -> bool:
	if ball == null or ball.state != Ball3D.State.HELD:
		return false
	return absf(sin(ball.dribble_t)) > 0.72


# Плавающий маркер над обработчиком, показывающий открытое окно перехвата
# (виден только когда защищаешься ТЫ, чтобы понимать удачный момент для выбивания).
func _make_steal_hint() -> void:
	var s := SphereMesh.new()
	s.radius = 0.16
	s.height = 0.32
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.85, 0.2)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.75, 0.1)
	steal_hint = MeshInstance3D.new()
	steal_hint.mesh = s
	steal_hint.material_override = m
	steal_hint.visible = false
	add_child(steal_hint)


func _update_steal_hint() -> void:
	if steal_hint == null:
		return
	var handler: Player3D = teams[possession_side].ball_handler()
	if possession_side == 0 or handler == null or not _steal_window_open():
		steal_hint.visible = false
		return
	steal_hint.visible = true
	steal_hint.global_position = handler.position + Vector3(0, 2.5, 0)
