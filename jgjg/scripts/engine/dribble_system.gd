# Система дриблинга и финтов.
# Шанс успеха = навык атакующего (handles/speed/flashiness) против защиты оппонента
# (defense/steals/strength). Дистанция до защитника усиливает его, но даёт шанс
# на "ankle breaker" (сломанная лодыжка) при большом перевесе.
class_name DribbleSystem
extends RefCounted

enum Move { CROSSOVER, BETWEEN_LEGS, BEHIND_BACK, STEP_BACK, SPIN, DRIVE }

const MOVE_INFO := {
	Move.CROSSOVER:    {"name": "Кроссовер",  "ease": 0.0,   "respect": 8,  "break": 0.30, "stun": 0.7, "push": 70.0,  "back": 0.0,  "turnover": -26.0},
	Move.BETWEEN_LEGS: {"name": "Между ног",  "ease": 5.0,   "respect": 6,  "break": 0.20, "stun": 0.5, "push": 55.0,  "back": 0.0,  "turnover": -30.0},
	Move.BEHIND_BACK:  {"name": "За спиной",  "ease": -5.0,  "respect": 12, "break": 0.40, "stun": 0.9, "push": 95.0,  "back": 0.0,  "turnover": -22.0},
	Move.STEP_BACK:    {"name": "Стэп-бэк",   "ease": 0.0,   "respect": 10, "break": 0.25, "stun": 0.6, "push": 0.0,   "back": 95.0, "turnover": -28.0},
	Move.SPIN:         {"name": "Спин-мув",   "ease": -8.0,  "respect": 14, "break": 0.45, "stun": 1.0, "push": 85.0,  "back": 0.0,  "turnover": -20.0},
	Move.DRIVE:        {"name": "Проход",     "ease": 12.0,  "respect": 5,  "break": 0.15, "stun": 0.4, "push": 130.0, "back": 0.0,  "turnover": -34.0},
}

# Выбор финта по направлению ввода относительно кольца.
static func move_from_input(dir: Vector2, toward_basket: Vector2) -> int:
	if dir.length() < 0.2:
		return Move.CROSSOVER
	if dir.normalized().dot(toward_basket.normalized()) < -0.5:
		return Move.STEP_BACK
	return Move.CROSSOVER

# Разрешение финта. Возвращает словарь с результатом.
static func resolve(attacker: PlayerStats, defender: PlayerStats, move: int, defender_distance: float, rng: RandomNumberGenerator, atk_bonus: float = 0.0) -> Dictionary:
	var info: Dictionary = MOVE_INFO[move]
	var proximity: float = clampf(1.0 - defender_distance / 170.0, 0.0, 1.0)

	var atk: float = attacker.handles * 0.60 + attacker.speed * 0.18 + attacker.flashiness * 0.12 + info.ease + atk_bonus + rng.randf_range(-14.0, 14.0)
	var dfn: float = defender.defense * 0.58 + defender.steals * 0.24 + defender.strength * 0.18 + proximity * 14.0 + rng.randf_range(-14.0, 14.0)
	var margin: float = atk - dfn

	var res := {
		"move": move,
		"move_name": info.name,
		"success": false,
		"ankle_broken": false,
		"turnover": false,
		"respect": 0,
		"defender_stun": 0.0,
		"push": info.push,
		"back": info.back,
		"text": "",
	}

	if margin > 0.0:
		res.success = true
		res.push = info.push
		res.back = info.back
		var break_need: float = 26.0 / maxf(info.break, 0.05)
		if margin > break_need and proximity > 0.4:
			res.ankle_broken = true
			res.defender_stun = info.stun
			res.respect = int(info.respect) + 22
			res.text = "%s! %s сломал лодыжку!" % [info.name, attacker.display_name]
		else:
			res.defender_stun = info.stun * 0.3
			res.respect = int(info.respect)
			res.text = "%s прошёл!" % info.name
	else:
		res.push = info.push * 0.25
		if margin < info.turnover:
			res.turnover = true
			res.text = "Потеря! %s съел мяч." % defender.display_name
		else:
			res.defender_stun = 0.15
			res.text = "Защита устояла."
	return res