# Мяч. Три состояния: в руках, в полёте (бросок/пас), свободный (отскок).
class_name Ball
extends Node2D

enum State { HELD, LOOSE, FLIGHT }

var state: int = State.HELD
# ЕДИНСТВЕННЫЙ владелец мяча (Single Source of Truth). Двое владеть не могут.
var current_owner: Player = null
var velocity: Vector2 = Vector2.ZERO

var flight_t: float = 0.0
var flight_dur: float = 1.0
var flight_from: Vector2 = Vector2.ZERO
var flight_to: Vector2 = Vector2.ZERO
var flight_arc: float = 40.0
var on_arrive: Callable = Callable()

@onready var sprite: Sprite2D = $Sprite2D

func _process(delta: float) -> void:
	sprite.rotation += delta * (2.0 if state == State.HELD else 5.0)
	match state:
		State.HELD:
			if current_owner:
				global_position = current_owner.position + _hold_offset()
		State.LOOSE:
			velocity = velocity.move_toward(Vector2.ZERO, 260.0 * delta)
			global_position += velocity * delta
			var b: Rect2 = CourtDef.BOUNDS
			if global_position.x < b.position.x or global_position.x > b.position.x + b.size.x:
				velocity.x = -velocity.x * 0.6
				global_position.x = clampf(global_position.x, b.position.x, b.position.x + b.size.x)
			if global_position.y < b.position.y or global_position.y > b.position.y + b.size.y:
				velocity.y = -velocity.y * 0.6
				global_position.y = clampf(global_position.y, b.position.y, b.position.y + b.size.y)
			if velocity.length() < 12.0:
				velocity = Vector2.ZERO
		State.FLIGHT:
			flight_t += delta
			var k: float = clampf(flight_t / flight_dur, 0.0, 1.0)
			global_position = flight_from.lerp(flight_to, k)
			sprite.position = Vector2(0, -sin(k * PI) * flight_arc)
			if k >= 1.0:
				sprite.position = Vector2.ZERO
				state = State.LOOSE
				velocity = Vector2.ZERO
				if on_arrive.is_valid():
					var cb: Callable = on_arrive
					on_arrive = Callable()
					cb.call()

func _hold_offset() -> Vector2:
	var f: Vector2 = current_owner.facing
	if f.length() < 0.1:
		f = Vector2.UP
	var perp := Vector2(-f.y, f.x)
	return perp * 17.0 + f * 7.0

# Строгая смена владельца: сначала ОБЯЗАТЕЛЬНО освобождаем прежнего,
# затем привязываем нового. Двое владеть мячом не могут.
# (имя set_owner конфликтует с Node.set_owner → set_ball_owner)
func set_ball_owner(new_owner: Player) -> void:
	if new_owner == current_owner:
		return
	if current_owner != null:
		current_owner.has_ball = false
		current_owner = null
	current_owner = new_owner
	if current_owner != null:
		current_owner.has_ball = true
		state = State.HELD
		sprite.position = Vector2.ZERO
		velocity = Vector2.ZERO

func attach_to(p: Player) -> void:
	set_ball_owner(p)

func detach() -> void:
	set_ball_owner(null)

func lose_at(pos: Vector2, vel: Vector2) -> void:
	detach()
	state = State.LOOSE
	global_position = pos
	velocity = vel

func launch(from: Vector2, to: Vector2, dur: float, arc: float, arrive: Callable) -> void:
	detach()
	state = State.FLIGHT
	flight_t = 0.0
	flight_dur = maxf(dur, 0.05)
	flight_from = from
	flight_to = to
	flight_arc = arc
	global_position = from
	on_arrive = arrive