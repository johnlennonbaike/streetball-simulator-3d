# Шкала "Уважение улиц". Заполняется от красивых финтов, кроссоверов,
# дальних бросков и данков. На максимуме открывает супер-режим (крутые броски).
class_name RespectMeter
extends RefCounted

const MAX_VALUE := 100.0
const SUPER_DURATION := 8.0

var value: float = 0.0
var super_active: bool = false
var super_time_left: float = 0.0

# Возвращает true, если шкала только что заполнилась.
func add(amount: float) -> bool:
	if super_active:
		return false
	value = clampf(value + amount, 0.0, MAX_VALUE)
	return value >= MAX_VALUE

func is_full() -> bool:
	return value >= MAX_VALUE and not super_active

func activate_super() -> bool:
	if is_full():
		super_active = true
		super_time_left = SUPER_DURATION
		value = 0.0
		return true
	return false

# Возвращает true, когда супер-режим закончился.
func update(delta: float) -> bool:
	if super_active:
		super_time_left -= delta
		if super_time_left <= 0.0:
			super_active = false
			return true
	return false

func ratio() -> float:
	return value / MAX_VALUE

func super_ratio() -> float:
	if not super_active:
		return 0.0
	return clampf(super_time_left / SUPER_DURATION, 0.0, 1.0)