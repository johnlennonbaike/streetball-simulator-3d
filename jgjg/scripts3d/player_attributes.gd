# PlayerAttributes — RPG-характеристики и бейджи игрока (Godot Resource).
# Используется поверх PlayerStats: задаёт бейджи (перки) и пересчёт шанса броска
# с учётом усталости. Ключевые поля: speed (бег), dunk_power, three_point_stat,
# defense, stamina. Бейджи: Limitless Range, Ankle Breaker, Clutch Shooter, Finisher, Lockdown.
class_name PlayerAttributes
extends Resource

enum Badge { LIMITLESS_RANGE, ANKLE_BREAKER, CLUTCH_SHOOTER, FINISHER, LOCKDOWN }

@export var speed: float = 70.0          # скорость бега
@export var dunk_power: float = 60.0     # сила данка / финиш сверху
@export var three_point_stat: float = 60.0
@export var defense: float = 60.0
@export var stamina: float = 100.0       # максимум выносливости
@export var badges: Array[int] = []      # список Badge


func has_badge(badge: int) -> bool:
	return badges.has(badge)


func add_badge(badge: int) -> void:
	if not badges.has(badge):
		badges.append(badge)


# Суммарная поправка к шансу броска: бейджи (плюс) и усталость (минус).
func shot_bonus(distance: float, arc: float, stamina_left: float) -> float:
	var b := 0.0
	if has_badge(Badge.LIMITLESS_RANGE) and distance > arc:
		b += 0.10                                   # точность издалека
	if has_badge(Badge.CLUTCH_SHOOTER):
		b += 0.05
	var fatigue: float = clampf(1.0 - stamina_left / maxf(stamina, 1.0), 0.0, 1.0)
	b -= fatigue * 0.18
	return b


# Пересчёт базового шанса броска с учётом активных бейджей и усталости.
func get_modified_shot_chance(base_chance: float, distance: float, arc: float, stamina_left: float) -> float:
	return clampf(base_chance + shot_bonus(distance, arc, stamina_left), 0.03, 0.99)


# Решение бота после заслона: Roll (под кольцо) или Pop (за дугу).
func prefers_roll() -> bool:
	return dunk_power >= three_point_stat