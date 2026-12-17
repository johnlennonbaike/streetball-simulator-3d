# Характеристики игрока. Все значения 0..100.
class_name PlayerStats
extends Resource

@export var display_name: String = "Игрок"
@export var number: int = 0
@export var speed: float = 70.0          # скорость бега
@export var handles: float = 70.0        # дриблинг / владение мячом
@export var shooting_inside: float = 68.0
@export var shooting_outside: float = 62.0
@export var finishing: float = 68.0      # завершение в проходе
@export var defense: float = 64.0
@export var steals: float = 60.0
@export var blocks: float = 55.0
@export var strength: float = 65.0
@export var flashiness: float = 60.0     # артистизм: ускоряет шкалу Уважения улиц
@export var stamina_max: float = 100.0

# Базовая вероятность попадания (0..1) до учёта тайминга.
func base_make_chance(distance: float, contested: float, arc: float = 336.0, shot_range: float = 900.0) -> float:
	var three: bool = distance > arc
	var skill: float = shooting_outside if three else shooting_inside
	var dist_factor: float = clampf(1.0 - distance / shot_range, 0.15, 1.0)
	var chance: float = (skill / 100.0) * dist_factor
	chance -= contested * 0.18
	return clampf(chance, 0.03, 0.98)

# Итоговая вероятность с учётом тайминга броска и супер-режима.
func shot_make_chance(distance: float, contested: float, timing: float, is_super: bool, arc: float = 336.0, shot_range: float = 900.0) -> float:
	var chance: float = base_make_chance(distance, contested, arc, shot_range)
	chance *= lerpf(0.55, 1.15, clampf(timing, 0.0, 1.0))
	if is_super:
		chance = maxf(chance, 0.95)
	return clampf(chance, 0.03, 0.99)