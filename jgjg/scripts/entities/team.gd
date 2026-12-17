# Команда: 3 игрока, счёт, шкала Уважения улиц.
class_name Team
extends RefCounted

var side: int = 0
var team_name: String = ""
var color: Color = Color.WHITE
var players: Array[Player] = []
var score: int = 0
var respect: RespectMeter = RespectMeter.new()

func ball_handler() -> Player:
	for p in players:
		if p.has_ball:
			return p
	return null

func has_ball() -> bool:
	return ball_handler() != null