# HUD: счёт, часы, шот-клок, шкалы Уважения улиц, метка вывода мяча,
# тайминг-бар броска, всплывающие сообщения и подсказка управления.
extends CanvasLayer

var _toast_time: float = 0.0

@onready var blue_name: Label = $BlueName
@onready var red_name: Label = $RedName
@onready var score: Label = $Score
@onready var game_clock_label: Label = $GameClock
@onready var shot_clock_label: Label = $ShotClock
@onready var clear_label: Label = $ClearLabel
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
@onready var controls: Label = $Controls

const METER_X := 426.0
const METER_W := 300.0


func setup(blue: String, red: String) -> void:
	blue_name.text = blue
	red_name.text = red
	controls.text = "WASD/стрелки — бег    J — бросок (держать/отпустить)    K — пас    L — финт    I — перехват    O — заслон    Q — сменить игрока    SPACE — супер-бросок    ESC — пауза"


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


func set_clear(is_cleared: bool, possession_side: int) -> void:
	if is_cleared:
		clear_label.text = "АТАКА РАЗРЕШЕНА"
		clear_label.modulate = Color(0.5, 1, 0.6)
	else:
		clear_label.text = "ВЫВЕДИ МЯЧ ЗА ДУГУ"
		clear_label.modulate = Color(1, 0.8, 0.4)
	clear_label.visible = possession_side == 0


func set_shot_meter(show_meter: bool, value: float, green_center: float, green_half: float, timing: float) -> void:
	meter_bg.visible = show_meter
	meter_fill.visible = show_meter
	meter_green.visible = show_meter
	meter_marker.visible = show_meter
	if not show_meter:
		return
	meter_fill.size.x = METER_W * clampf(value, 0.0, 1.0)
	var gc: float = clampf(green_center, 0.0, 1.0)
	var gh: float = clampf(green_half, 0.0, 0.5)
	meter_green.position.x = METER_X + METER_W * (gc - gh)
	meter_green.size.x = METER_W * gh * 2.0
	if timing > 0.95:
		meter_green.color = Color(0.3, 1, 0.4)
	else:
		meter_green.color = Color(0.3, 0.7, 0.3)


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