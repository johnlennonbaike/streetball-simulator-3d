# Команда 3x3 в 3D (аналог Team, но для Player3D).
class_name Team3
extends RefCounted

var side: int = 0
var team_name: String = ""
var players: Array[Player3D] = []
var score: int = 0
var respect: RespectMeter = RespectMeter.new()

func ball_handler() -> Player3D:
	for p in players:
		if p.has_ball:
			return p
	return null

func has_ball() -> bool:
	return ball_handler() != null