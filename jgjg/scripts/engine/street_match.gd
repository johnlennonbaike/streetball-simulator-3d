# StreetMatch — ядро/движок матча стритбола 3x3.
# Здесь живут: правила, смена владения и "вывод мяча" (clear), шот-клок,
# розыгрыш финтов/бросков/пасов/перехватов, судья, Уважение улиц и трэш-ток.
extends Node2D

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const BALL_SCENE := preload("res://scenes/ball.tscn")
const TEX_BLUE := preload("res://assets/generated/player_blue.png")
const TEX_RED := preload("res://assets/generated/player_red.png")

const BLUE := Color(0.30, 0.52, 1.0)
const RED := Color(1.0, 0.36, 0.36)

var rng := RandomNumberGenerator.new()
var ball: Ball
var players: Array[Player] = []
var teams: Array[Team] = []
var referee := Referee.new()

var possession_side: int = 0
var cleared: bool = false
var shot_clock: float = CourtDef.SHOT_CLOCK
var game_clock: float = CourtDef.GAME_CLOCK
var resolving: bool = false
var game_over: bool = false
var paused: bool = false

var controlled: Player = null
var defend_index: int = 0

var charging: bool = false
var charge_t: float = 0.0
var charge_dir: float = 1.0
var action_cooldown: float = 0.0
var ai_think: Dictionary = {}

@onready var entities: Node2D = $Entities
@onready var hud: CanvasLayer = $HUD


func _ready() -> void:
	rng.randomize()
	_build_teams()
	_spawn_ball()
	possession_side = 0
	_reset_positions()
	_assign_control_force()
	hud.setup(teams[0].team_name, teams[1].team_name)


# ---------------------------------------------------------------- построение
func _build_teams() -> void:
	var blue := Team.new()
	blue.side = 0
	blue.team_name = "УЛИЦА (ты)"
	blue.color = BLUE
	blue.players.clear()

	var red := Team.new()
	red.side = 1
	red.team_name = "СОПЕРНИКИ"
	red.color = RED

	teams = [blue, red]

	var blue_stats: Array[PlayerStats] = [
		_make_stats("Ты", 1, 74, 82, 66, 58, 72, 66, 72, 58, 78, 80),
		_make_stats("Зуко", 7, 70, 68, 74, 64, 78, 68, 62, 60, 70, 62),
		_make_stats("Тигр", 23, 66, 60, 60, 70, 74, 72, 58, 74, 78, 55),
	]
	var red_stats: Array[PlayerStats] = [
		_make_stats("Кобра", 3, 72, 74, 70, 62, 74, 70, 74, 62, 66, 74),
		_make_stats("Стена", 11, 64, 58, 58, 72, 70, 78, 60, 76, 62, 50),
		_make_stats("Снайпер", 30, 68, 66, 78, 56, 70, 62, 70, 56, 60, 72),
	]
	for s in blue_stats:
		blue.players.append(_instance_player(s, 0))
	for s in red_stats:
		red.players.append(_instance_player(s, 1))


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


func _instance_player(stats: PlayerStats, side: int) -> Player:
	var p: Player = PLAYER_SCENE.instantiate()
	entities.add_child(p)
	p.setup(stats, side)
	p.get_node("Sprite2D").texture = TEX_BLUE if side == 0 else TEX_RED
	players.append(p)
	ai_think[p] = rng.randf_range(0.5, 1.2)
	return p


func _spawn_ball() -> void:
	ball = BALL_SCENE.instantiate()
	entities.add_child(ball)


# ---------------------------------------------------------------- главный цикл
func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		paused = not paused
		hud.set_paused(paused)
	if paused:
		return

	_handle_reload()
	if game_over:
		return

	action_cooldown = maxf(0.0, action_cooldown - delta)
	_update_charge(delta)
	_update_clocks(delta)
	_update_human(delta)
	_update_ai(delta)
	_update_ball_pickup()
	_check_cleared()
	_update_respect(delta)
	_update_hud()


func _handle_reload() -> void:
	if game_over and Input.is_action_just_pressed("shoot"):
		get_tree().reload_current_scene()


func _update_clocks(delta: float) -> void:
	if resolving or ball.state == Ball.State.FLIGHT:
		return
	game_clock -= delta
	shot_clock -= delta
	if shot_clock <= 0.0:
		_toast("Шот-клок! Потеря владения.", Color(1, 0.7, 0.3))
		_set_possession(1 - possession_side, true)
	if game_clock <= 0.0:
		_end_game()


# ---------------------------------------------------------------- управление
func _assign_control_force() -> void:
	if possession_side == 0:
		controlled = teams[0].ball_handler()
	else:
		controlled = _pick_defender()


func _pick_defender() -> Player:
	var handler: Player = teams[possession_side].ball_handler()
	var target: Vector2 = handler.position if handler else ball.global_position
	var best: Player = null
	var bd: float = 1e9
	for p in teams[0].players:
		var d: float = p.position.distance_to(target)
		if d < bd:
			bd = d
			best = p
	return best


func _cycle_defender() -> void:
	var list: Array[Player] = teams[0].players
	defend_index = (defend_index + 1) % list.size()
	controlled = list[defend_index]


func _update_human(_delta: float) -> void:
	if possession_side == 0:
		var h: Player = teams[0].ball_handler()
		if h:
			controlled = h
	if controlled == null:
		return

	var dir: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	controlled.desired_dir = dir

	if controlled.has_ball:
		if Input.is_action_just_pressed("shoot"):
			_start_charge()
		if Input.is_action_just_released("shoot") and charging:
			_release_shot(false)
		if Input.is_action_just_pressed("pass"):
			_pass(controlled)
		if Input.is_action_just_pressed("trick"):
			_trick(controlled)
		if Input.is_action_just_pressed("super"):
			_super_action()
	else:
		charging = false
		if Input.is_action_just_pressed("steal"):
			_attempt_steal(controlled)
		if Input.is_action_just_pressed("screen"):
			_call_screen(controlled)
		if Input.is_action_just_pressed("switch"):
			_cycle_defender()


# ---------------------------------------------------------------- бросок
func _start_charge() -> void:
	if resolving or game_over:
		return
	if not cleared:
		_toast("Сначала выведи мяч за дугу (clear)!", Color(1, 0.8, 0.4))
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
	return clampf(1.0 - absf(charge_t - 0.9) / 0.45, 0.0, 1.0)


func _release_shot(is_super: bool) -> void:
	charging = false
	if controlled == null or not controlled.has_ball:
		return
	_shoot(controlled, _timing_quality(), is_super)


func _shoot(shooter: Player, timing: float, is_super: bool) -> void:
	if resolving:
		return
	var dist: float = shooter.position.distance_to(CourtDef.BASKET)
	var contested: float = _contest(shooter)
	var sup: bool = is_super or teams[shooter.side].respect.super_active
	var res: Dictionary = ShotSystem.resolve(shooter.stats, dist, contested, timing, sup, rng)
	resolving = true
	var dur: float = clampf(dist / 900.0, 0.35, 0.9)
	ball.launch(shooter.position, CourtDef.BASKET, dur, 80.0, _on_shot_arrive.bind(res, dist, shooter))


func _on_shot_arrive(res: Dictionary, _dist: float, shooter: Player) -> void:
	if res.made:
		var pts: int = res.points
		teams[shooter.side].score += pts
		teams[shooter.side].respect.add(16.0 if pts == 2 else 9.0)
		_toast_event("made_three" if pts == 2 else "made_close")
		_toast("%s: +%d %s" % [shooter.stats.display_name, pts, "из-за дуги!" if pts == 2 else "очко"], Color(0.5, 1, 0.6))
		_check_win()
		if not game_over:
			await get_tree().create_timer(0.7).timeout
			_set_possession(1 - shooter.side, true)
	else:
		_toast_event("miss")
		var off := Vector2(rng.randf_range(-80, 80), rng.randf_range(40, 130))
		var vel := Vector2(rng.randf_range(-120, 120), rng.randf_range(70, 190))
		ball.lose_at(CourtDef.BASKET + off, vel)
		resolving = false


func _contest(p: Player) -> float:
	var c: float = 0.0
	for o in players:
		if o.side == p.side:
			continue
		var d: float = o.position.distance_to(p.position)
		if d < 130.0:
			c = maxf(c, clampf(1.0 - d / 130.0, 0.0, 1.0))
	return c


func _super_action() -> void:
	var r: RespectMeter = teams[0].respect
	if r.super_active and controlled and controlled.has_ball:
		_shoot(controlled, 1.0, true)
	elif r.is_full():
		r.activate_super()
		_toast_event("super")
		_toast("УВАЖЕНИЕ УЛИЦ! Супер-режим НБА 2014!", Color(1, 0.9, 0.3))


# ---------------------------------------------------------------- пас
func _pass(passer: Player) -> void:
	if resolving or not passer.has_ball:
		return
	var mate: Player = _best_pass_target(passer)
	if mate == null:
		return
	resolving = true
	var d: float = passer.position.distance_to(mate.position)
	ball.launch(passer.position, mate.position, clampf(d / 1300.0, 0.12, 0.45), 45.0, _on_pass_arrive.bind(mate))


func _best_pass_target(passer: Player) -> Player:
	var mate: Player = null
	var best: float = -1e9
	for p in teams[passer.side].players:
		if p == passer:
			continue
		var opp: Player = _nearest_opponent(p)
		var openness: float = 1e9
		if opp:
			openness = p.position.distance_to(opp.position)
		var toward: float = -p.position.distance_to(CourtDef.BASKET) * 0.15
		var score: float = openness + toward
		if score > best:
			best = score
			mate = p
	return mate


func _on_pass_arrive(mate: Player) -> void:
	var opp: Player = _nearest_opponent(mate)
	if opp and opp.position.distance_to(mate.position) < 60.0:
		if rng.randf() < opp.stats.steals / 240.0:
			ball.attach_to(opp)
			_toast_event("steal")
			_set_possession(opp.side, false)
			return
	ball.attach_to(mate)
	resolving = false


# ---------------------------------------------------------------- финты
func _trick(handler: Player) -> void:
	if resolving or not handler.has_ball:
		return
	var defender: Player = _nearest_opponent(handler)
	if defender == null:
		return
	var dist: float = handler.position.distance_to(defender.position)
	var toward: Vector2 = (CourtDef.BASKET - handler.position).normalized()
	var move: int = DribbleSystem.move_from_input(handler.desired_dir, toward)
	var res: Dictionary = DribbleSystem.resolve(handler.stats, defender.stats, move, dist, rng)
	_apply_trick(handler, defender, res, toward)


func _apply_trick(handler: Player, defender: Player, res: Dictionary, toward: Vector2) -> void:
	if res.success:
		var dirp: Vector2 = handler.desired_dir
		if dirp.length() < 0.2:
			dirp = toward
		var push: Vector2 = dirp.normalized() * res.push - toward * res.back
		handler.position += push
		var b: Rect2 = CourtDef.BOUNDS
		handler.position.x = clampf(handler.position.x, b.position.x, b.position.x + b.size.x)
		handler.position.y = clampf(handler.position.y, b.position.y, b.position.y + b.size.y)
		defender.stun = maxf(defender.stun, res.defender_stun)
		teams[handler.side].respect.add(res.respect)
		if res.ankle_broken:
			_toast_event("ankle_break")
		_toast(res.text, Color(0.55, 1, 0.65))
	else:
		if res.turnover:
			ball.attach_to(defender)
			_toast_event("turnover")
			_set_possession(defender.side, false)
		else:
			_toast(res.text, Color(0.85, 0.85, 0.85))


# ---------------------------------------------------------------- защита
func _attempt_steal(defender: Player) -> void:
	if defender == null or defender.is_stunned() or action_cooldown > 0.0:
		return
	var handler: Player = teams[possession_side].ball_handler()
	if handler == null:
		return
	var dist: float = defender.position.distance_to(handler.position)
	if dist > 62.0:
		return
	action_cooldown = 0.5
	var contact: float = clampf(1.0 - dist / 62.0, 0.0, 1.0) * 0.85
	var adj: Dictionary = referee.adjudicate(contact, defender.stats, handler.stats, rng)
	if adj.is_foul and adj.called:
		_toast_event("foul_called")
		_toast(adj.text, Color(1, 0.8, 0.3))
		return
	var steal_chance: float = defender.stats.steals / 100.0 * 0.55 + (1.0 - handler.stats.handles / 100.0) * 0.30
	if rng.randf() < steal_chance:
		ball.attach_to(defender)
		_toast_event("steal")
		_set_possession(defender.side, false)
	else:
		defender.stun = 0.28
		if adj.is_foul and not adj.called:
			_toast_event("foul_uncalled")
			_toast(adj.text, Color(1, 0.6, 0.2))
		else:
			_toast("Перехват не удался.", Color(0.8, 0.8, 0.8))


func _call_screen(p: Player) -> void:
	var handler: Player = teams[possession_side].ball_handler()
	if handler == null or handler.side != p.side:
		return
	var defender: Player = _defender_of(handler)
	if defender == null:
		return
	var mate: Player = null
	var bd: float = 1e9
	for m in teams[p.side].players:
		if m == handler or m == p:
			continue
		var d: float = m.position.distance_to(defender.position)
		if d < bd:
			bd = d
			mate = m
	if mate:
		mate.screen_target = defender
		mate.screen_timer = 2.5
		_toast("Заслон!", Color(0.7, 0.9, 1))


# ---------------------------------------------------------------- AI
func _update_ai(delta: float) -> void:
	var offense: Team = teams[possession_side]
	var defense: Team = teams[1 - possession_side]
	var handler: Player = offense.ball_handler()

	for p in players:
		if p == controlled:
			continue
		if ball.state == Ball.State.LOOSE:
			p.desired_dir = (ball.global_position - p.position).normalized()
			continue
		if p.side == possession_side:
			_ai_offense(p, handler, offense, delta)
		else:
			_ai_defense(p, handler, defense, delta)


func _ai_offense(p: Player, handler: Player, _offense: Team, delta: float) -> void:
	# заслон
	if p.screen_target != null and p.screen_timer > 0.0:
		var d: Player = p.screen_target
		var scr: Vector2 = d.position
		p.desired_dir = (scr - p.position).normalized()
		if p.position.distance_to(scr) < 26.0:
			d.stun = maxf(d.stun, 0.2)
		return

	if p == handler:
		_ai_handler(p, delta)
		return

	var spot: Vector2 = _spacing_spot(p)
	p.desired_dir = (spot - p.position).normalized() if p.position.distance_to(spot) > 18.0 else Vector2.ZERO


func _spacing_spot(p: Player) -> Vector2:
	var idx: int = teams[p.side].players.find(p)
	var t: float = Time.get_ticks_msec() / 1000.0 + idx * 2.0
	var base: Vector2 = Vector2(250, 470) if idx % 2 == 1 else Vector2(902, 470)
	base += Vector2(sin(t * 0.6) * 55.0, cos(t * 0.5) * 45.0)
	return base


func _ai_handler(h: Player, delta: float) -> void:
	# сначала вывести мяч за дугу
	if not cleared:
		h.desired_dir = (h.position - CourtDef.BASKET).normalized()
		return

	ai_think[h] = float(ai_think.get(h, 1.0)) - delta
	if ai_think[h] <= 0.0:
		ai_think[h] = rng.randf_range(0.7, 1.4)
		_ai_handler_decide(h)

	var toward: Vector2 = (CourtDef.BASKET - h.position).normalized()
	h.desired_dir = toward * 0.75


func _ai_handler_decide(h: Player) -> void:
	if resolving:
		return
	var dist: float = h.position.distance_to(CourtDef.BASKET)
	var contested: float = _contest(h)
	var defender: Player = _nearest_opponent(h)

	if dist < 540.0 and (contested < 0.35 or rng.randf() < 0.25):
		if rng.randf() < 0.55:
			_shoot(h, rng.randf_range(0.62, 0.96), false)
			return
	if rng.randf() < 0.30:
		_pass(h)
		return
	if defender and h.position.distance_to(defender.position) < 85.0:
		var toward: Vector2 = (CourtDef.BASKET - h.position).normalized()
		var move: int = DribbleSystem.move_from_input(toward, toward)
		var res: Dictionary = DribbleSystem.resolve(h.stats, defender.stats, move, h.position.distance_to(defender.position), rng)
		_apply_trick(h, defender, res, toward)


func _ai_defense(p: Player, handler: Player, _defense: Team, _delta: float) -> void:
	if handler == null:
		return
	var on_ball: Player = _defender_of(handler)
	if p == on_ball:
		var target: Vector2 = handler.position.lerp(CourtDef.BASKET, 0.16)
		p.desired_dir = (target - p.position).normalized()
		if p.position.distance_to(handler.position) < 55.0 and action_cooldown <= 0.0 and rng.randf() < 0.02:
			_attempt_steal(p)
	else:
		var man: Player = p.mark
		if man == null:
			p.desired_dir = (CourtDef.BASKET - p.position).normalized()
			return
		var target2: Vector2 = man.position.lerp(CourtDef.BASKET, 0.12)
		p.desired_dir = (target2 - p.position).normalized()


func _defender_of(man: Player) -> Player:
	for p in players:
		if p.side != man.side and p.mark == man:
			return p
	return null


func _nearest_opponent(p: Player) -> Player:
	var best: Player = null
	var bd: float = 1e9
	for o in players:
		if o.side == p.side:
			continue
		var d: float = o.position.distance_to(p.position)
		if d < bd:
			bd = d
			best = o
	return best


# ---------------------------------------------------------------- владение/подбор
func _update_ball_pickup() -> void:
	if ball.state != Ball.State.LOOSE:
		return
	var best: Player = null
	var bd: float = 34.0
	for p in players:
		if p.is_stunned():
			continue
		var d: float = p.position.distance_to(ball.global_position)
		if d < bd:
			bd = d
			best = p
	if best == null:
		return
	var same_team: bool = best.side == possession_side
	ball.attach_to(best)
	shot_clock = CourtDef.SHOT_CLOCK
	resolving = false
	if not same_team:
		# подбор в защите — надо заново выводить мяч за дугу
		possession_side = best.side
		cleared = false
		_rebuild_matchups()
		_toast("Подбор в защите! Выводи мяч за дугу.", Color(0.8, 0.9, 1))
	_assign_control_force()


func _check_cleared() -> void:
	if cleared:
		return
	var h: Player = teams[possession_side].ball_handler()
	if h and CourtDef.is_cleared(h.position):
		cleared = true
		_toast("Мяч выведен за дугу — атакуй!", Color(0.6, 0.9, 1))


func _set_possession(p_side: int, reset: bool) -> void:
	possession_side = p_side
	cleared = false
	shot_clock = CourtDef.SHOT_CLOCK
	resolving = false
	charging = false
	if reset:
		_reset_positions()
	else:
		_rebuild_matchups()
	_assign_control_force()


func _rebuild_matchups() -> void:
	var offense: Team = teams[possession_side]
	var defense: Team = teams[1 - possession_side]
	for i in defense.players.size():
		defense.players[i].mark = offense.players[i]
		defense.players[i].screen_target = null


func _reset_positions() -> void:
	var offense: Team = teams[possession_side]
	var defense: Team = teams[1 - possession_side]
	var off_spots: Array[Vector2] = [Vector2(576, 330), Vector2(410, 425), Vector2(742, 425)]
	var def_spots: Array[Vector2] = [Vector2(576, 210), Vector2(430, 305), Vector2(722, 305)]
	for i in offense.players.size():
		offense.players[i].position = off_spots[i]
		offense.players[i].velocity = Vector2.ZERO
		offense.players[i].stun = 0.0
	for i in defense.players.size():
		defense.players[i].position = def_spots[i]
		defense.players[i].velocity = Vector2.ZERO
		defense.players[i].stun = 0.0
	_rebuild_matchups()
	ball.attach_to(offense.players[0])


# ---------------------------------------------------------------- уважение/итоги
func _update_respect(delta: float) -> void:
	for t in teams:
		if t.respect.update(delta):
			_toast("Супер-режим закончился.", Color(0.9, 0.9, 0.6))


func _check_win() -> void:
	var b: int = teams[0].score
	var r: int = teams[1].score
	if b >= CourtDef.WINNING_SCORE or r >= CourtDef.WINNING_SCORE:
		_end_game()


func _end_game() -> void:
	if game_over:
		return
	game_over = true
	resolving = true
	var b: int = teams[0].score
	var r: int = teams[1].score
	var text: String
	if b >= r:
		text = "ПОБЕДА! %d : %d — улица твоя." % [b, r]
	else:
		text = "Поражение. %d : %d" % [b, r]
	hud.show_game_over("%s\n\n%s\n\n[SHOOT] — заново" % [text, TrashTalk.line("game_over", rng)])


# ---------------------------------------------------------------- HUD
func _update_hud() -> void:
	hud.set_score(teams[0].score, teams[1].score)
	hud.set_clock(game_clock, shot_clock)
	hud.set_respect(teams[0].respect, teams[1].respect)
	hud.set_clear(cleared, possession_side)
	if charging:
		hud.set_shot_meter(true, charge_t, 0.9, 0.45, _timing_quality())
	else:
		hud.set_shot_meter(false, 0.0, 0.0, 0.0, 0.0)


func _toast(text: String, color: Color) -> void:
	hud.toast(text, color)


func _toast_event(event: String) -> void:
	var l: String = TrashTalk.line(event, rng)
	if l != "":
		hud.toast(l, Color(1.0, 0.95, 0.6))
