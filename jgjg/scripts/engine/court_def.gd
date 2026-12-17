# Ядро: геометрия площадки и константы правил стритбола 3x3.
class_name CourtDef
extends RefCounted

# Кольцо (одно, как в стритболе). Верх площадки.
const BASKET := Vector2(576, 118)
# Дуга: за ней бросок стоит 2 очка, внутри — 1 очко.
# Это же линия "вывода мяча" (clear) после смены владения.
const ARC_RADIUS := 336.0
const RIM_RADIUS := 42.0

# Игровая зона площадки (игроки и мяч ограничены ею).
const BOUNDS := Rect2(72, 150, 1008, 468)

# Правила.
const WINNING_SCORE := 21      # до 21 очка
const SHOT_CLOCK := 12.0       # шот-клок 12 секунд (как в официальном 3x3)
const GAME_CLOCK := 240.0      # 4 минуты

static func is_three(dist_from_basket: float) -> bool:
	return dist_from_basket > ARC_RADIUS

static func is_cleared(pos: Vector2) -> bool:
	return pos.distance_to(BASKET) > ARC_RADIUS