# UIOverlay — панель подсказок управления.
# Текст динамически меняется в зависимости от фазы: в АТАКЕ показываются
# броски/пас/финты, в ЗАЩИТЕ — отбор мяча и смена игрока.
class_name UIOverlay
extends Control

@onready var _label: Label = $Label

const ATTACK_TEXT := "[W/A/S/D] — Бег    [Shift] — Спринт / Финт+стрелка    [J] — Бросок    [K] — Пас    [Space] — Данк/Супер    [Esc] — Пауза"
const DEFENSE_TEXT := "[W/A/S/D] — Бег    [Shift] — Спринт    [F] — Отбор мяча (Steal)    [Q] — Сменить игрока    [Esc] — Пауза"


# defending = true → фаза защиты (мяч у соперника), false → фаза атаки.
func set_phase(defending: bool) -> void:
	_label.text = DEFENSE_TEXT if defending else ATTACK_TEXT