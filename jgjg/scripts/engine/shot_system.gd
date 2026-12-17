# Система броска: считает попадание, очки (1 / 2), с учётом тайминга и защиты.
class_name ShotSystem
extends RefCounted

static func resolve(stats: PlayerStats, distance: float, contested: float, timing: float, is_super: bool, rng: RandomNumberGenerator, arc: float = 336.0, shot_range: float = 900.0, bonus: float = 0.0) -> Dictionary:
	var chance: float = clampf(stats.shot_make_chance(distance, contested, timing, is_super, arc, shot_range) + bonus, 0.03, 0.99)
	# Попадание в «зелёную зону» идеального тайминга (timing >= 0.85) даёт 95% шанс.
	if timing >= 0.85:
		chance = maxf(chance, 0.95 - contested * 0.12)
	var made: bool = rng.randf() < chance
	var points: int = 2 if distance > arc else 1
	if is_super:
		made = true
		points = maxi(points, 2)
	return {"made": made, "points": points, "chance": chance}