# Отрисовка уличной площадки (вид сверху). Геометрия совпадает с логикой
# матча, поэтому дуга на экране = линия 2 очков и линия "вывода мяча".
extends Node2D

func _draw() -> void:
	var size := Vector2(1152, 648)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.09, 0.11))

	var b: Rect2 = CourtDef.BOUNDS
	var court := Rect2(b.position - Vector2(34, 30), b.size + Vector2(68, 58))
	# асфальт
	draw_rect(court, Color(0.24, 0.22, 0.24))
	draw_rect(court, Color(0.12, 0.12, 0.14), false, 4.0)
	# лёгкая сетка-разметка асфальта
	var x := court.position.x
	while x < court.position.x + court.size.x:
		draw_line(Vector2(x, court.position.y), Vector2(x, court.position.y + court.size.y), Color(1, 1, 1, 0.015), 1.0)
		x += 48.0

	# трёхсекундная зона (краска)
	var key_w := 210.0
	var key_h := 236.0
	var key := Rect2(Vector2(CourtDef.BASKET.x - key_w / 2, CourtDef.BASKET.y), Vector2(key_w, key_h))
	draw_rect(key, Color(0.34, 0.26, 0.21))
	draw_rect(key, Color(0.96, 0.86, 0.55), false, 4.0)

	# дуга (2 очка / clear)
	draw_arc(CourtDef.BASKET, CourtDef.ARC_RADIUS, deg_to_rad(13), deg_to_rad(167), 96, Color(1.0, 0.85, 0.4), 5.0, true)

	# штрафной круг
	draw_arc(Vector2(CourtDef.BASKET.x, CourtDef.BASKET.y + key_h), 84.0, 0.0, TAU, 64, Color(1.0, 0.86, 0.55, 0.55), 3.0)

	# щит
	var board_y := CourtDef.BASKET.y - 24.0
	draw_rect(Rect2(Vector2(CourtDef.BASKET.x - 70, board_y), Vector2(140, 8)), Color(0.85, 0.85, 0.9))

	# кольцо (наземная правда для логики)
	draw_arc(CourtDef.BASKET, CourtDef.RIM_RADIUS, 0.0, TAU, 48, Color(1.0, 0.42, 0.12), 5.0, true)