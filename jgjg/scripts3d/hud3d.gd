# HUD для 3D-режима: счёт, часы, шот-клок, шкалы Уважения, тайминг-бар броска,
# всплывающие сообщения + ИНДИКАТОР ФАЗЫ (АТАКА/ЗАЩИТА), индикатор вывода мяча
# за дугу и динамическая панель подсказок управления (меняется по фазе).
extends CanvasLayer

var _toast_time: float = 0.0

@onready var blue_name: Label = $BlueName
@onready var red_name: Label = $RedName
@onready var score: Label = $Score
@onready var game_clock_label: Label = $GameClock
@onready var shot_clock_label: Label = $ShotClock
@onready var blue_respect: ProgressBar = $BlueRespect
@onready var red_respect: ProgressBar = $RedRespect
@onready var blue_super: Label = $BlueSuper
@onready var red_super: Label = $RedSuper
@onready var toast_label: Label = $Toast
@onready var meter_bg: ColorRect = $MeterBG
@onready var meter_fill: ColorRect = $MeterFill
@onready var meter_green: ColorRect = $MeterGreen
@onready var meter_marker: ColorRect = $MeterMarker
@onready var game_over_label: Label = $GameOver
@onready var paused_label: Label = $Paused
@onready var phase_label: Label = $Phase
@onready var clear_hint: Label = $ClearHint
@onready var controls_overlay: UIOverlay = $ControlsOverlay
@onready var replay_label: Label = $Replay
@onready var stamina_bar: ProgressBar = $StaminaBar

const METER_X := 426.0
const METER_W := 300.0


func setup(blue: String, red: String) -> void:
	blue_name.text = blue
	red_name.text = red
	set_phase(false)
	set_clear_hint(false)


# Фаза игры: ЗАЩИТА (мяч у соперника) или АТАКА. Обновляет индикатор фазы
# и текст панели подсказок управления.
func set_phase(defending: bool) -> void:
	phase_label.text = "ЗАЩИТА" if defending else "АТАКА"
	phase_label.modulate = Color(1.0, 0.72, 0.35) if defending else Color(0.6, 1.0, 0.7)
	controls_overlay.set_phase(defending)


# Индикатор правила вывода мяча за дугу (виден, когда мяч нужно вывести).
func set_clear_hint(show_hint: bool) -> void:
	clear_hint.visible = show_hint


# Плашка «REPLAY» во время повтора яркого момента.
func show_replay(on: bool) -> void:
	replay_label.visible = on


func set_score(blue: int, red: int) -> void:
	score.text = "%d  :  %d" % [blue, red]


func set_clock(game: float, shot: float) -> void:
	var g: int = int(maxf(game, 0.0))
	game_clock_label.text = "%d:%02d" % [int(floor(g / 60.0)), g % 60]
	shot_clock_label.text = "%02d" % int(ceil(maxf(shot, 0.0)))
	shot_clock_label.modulate = Color(1, 0.5, 0.4) if shot < 5.0 else Color(1, 1, 1)


func set_respect(blue: RespectMeter, red: RespectMeter) -> void:
	blue_respect.value = blue.ratio() * 100.0
	red_respect.value = red.ratio() * 100.0
	blue_super.visible = blue.super_active
	red_super.visible = red.super_active


func set_shot_meter(show_meter: bool, value: float, green_center: float, green_half: float, timing: float, screen_pos: Vector2 = Vector2(-1.0, -1.0)) -> void:
	meter_bg.visible = show_meter
	meter_fill.visible = show_meter
	meter_green.visible = show_meter
	meter_marker.visible = show_meter
	if not show_meter:
		return
	var base_x: float = METER_X
	var base_y: float = 556.0
	if screen_pos.x >= 0.0:
		base_x = clampf(screen_pos.x - METER_W * 0.5, 24.0, 1128.0 - METER_W)
		base_y = clampf(screen_pos.y - 36.0, 48.0, 580.0)
	meter_bg.position = Vector2(base_x, base_y)
	meter_fill.position = Vector2(base_x, base_y)
	meter_fill.size.x = METER_W * clampf(value, 0.0, 1.0)
	meter_marker.position = Vector2(base_x + METER_W * clampf(value, 0.0, 1.0), base_y - 3.0)
	var gc: float = clampf(green_center, 0.0, 1.0)
	var gh: float = clampf(green_half, 0.0, 0.5)
	meter_green.position = Vector2(base_x + METER_W * (gc - gh), base_y)
	meter_green.size.x = METER_W * gh * 2.0
	meter_green.color = Color(0.3, 1, 0.4) if timing >= 0.85 else Color(0.3, 0.7, 0.3)


# Полоска выносливости (ProgressBar), привязанная к ногам активного игрока
# на экране через Camera3D.unproject_position().
func set_stamina_bar(show_bar: bool, stamina_val: float, exhausted: bool, screen_pos: Vector2) -> void:
	stamina_bar.visible = show_bar
	if not show_bar:
		return
	stamina_bar.value = clampf(stamina_val, 0.0, 100.0)
	var w: float = 88.0
	var h: float = 10.0
	stamina_bar.size = Vector2(w, h)
	stamina_bar.position = Vector2(
		clampf(screen_pos.x - w * 0.5, 16.0, 1136.0 - w),
		clampf(screen_pos.y + 8.0, 24.0, 610.0)
	)
	if exhausted or stamina_val < 20.0:
		stamina_bar.modulate = Color(1.0, 0.32, 0.32, 0.95)
	else:
		stamina_bar.modulate = Color(0.35, 0.95, 0.55, 0.92)


func toast(text: String, color: Color) -> void:
	toast_label.text = text
	toast_label.modulate = color
	_toast_time = 2.2


func show_game_over(text: String) -> void:
	game_over_label.text = text
	game_over_label.visible = true


func set_paused(p: bool) -> void:
	paused_label.visible = p


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		toast_label.modulate.a = clampf(_toast_time, 0.0, 1.0)
		if _toast_time <= 0.0:
			toast_label.text = ""