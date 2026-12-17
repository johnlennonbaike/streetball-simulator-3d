# Уличный судья. Иногда "не замечает" жёсткие фолы (контакт больше — видит чаще,
# но улица есть улица: vision всего ~0.62).
class_name Referee
extends RefCounted

var vision: float = 0.62
var toughness: float = 0.5

# contact 0..1 — жёсткость столкновения.
func adjudicate(contact: float, _defender: PlayerStats, _attacker: PlayerStats, rng: RandomNumberGenerator) -> Dictionary:
	var is_foul: bool = contact > (0.35 + toughness * 0.3)
	var called: bool = false
	if is_foul:
		called = rng.randf() < vision * (0.6 + contact * 0.8)
	var res := {"is_foul": is_foul, "called": called, "text": ""}
	if is_foul and called:
		res.text = "Свисток! Фол."
	elif is_foul and not called:
		res.text = "Судья отвернулся... играем дальше!"
	return res