# Игрок стритбола. Движется по площадке (вид сверху). Решения о движении
# задаёт либо человек (desired_dir из ввода), либо AI матча.
class_name Player
extends Node2D

const BASE_SPEED := 250.0

var stats: PlayerStats
var side: int = 0                 # 0 = ты (синие), 1 = соперники (красные)
var controlled: bool = false
var has_ball: bool = false
var desired_dir: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2.UP
var stamina: float = 100.0
var stun: float = 0.0             # оглушение (сломанная лодыжка и т.п.)
var screen_timer: float = 0.0
var mark: Player = null           # кого опекает (в защите)
var screen_target: Player = null  # кого заслоняет

@onready var sprite: Sprite2D = $Sprite2D

func setup(p_stats: PlayerStats, p_side: int) -> void:
	stats = p_stats
	side = p_side
	stamina = p_stats.stamina_max

func is_stunned() -> bool:
	return stun > 0.0

func _physics_process(delta: float) -> void:
	if stats == null:
		return
	if screen_timer > 0.0:
		screen_timer -= delta

	var max_stamina: float = stats.stamina_max
	var speed: float = BASE_SPEED * (0.62 + 0.38 * (stamina / max_stamina)) * (stats.speed / 70.0)

	if stun > 0.0:
		stun -= delta
		velocity = velocity.lerp(Vector2.ZERO, clampf(delta * 6.0, 0.0, 1.0))
	else:
		var d: Vector2 = desired_dir
		if d.length() > 1.0:
			d = d.normalized()
		velocity = d * speed
		if d.length() > 0.05:
			facing = d.normalized()

	if has_ball:
		stamina = maxf(20.0, stamina - delta * (2.0 + velocity.length() * 0.012))
	else:
		stamina = minf(max_stamina, stamina + delta * 9.0)

	position += velocity * delta
	var b: Rect2 = CourtDef.BOUNDS
	position.x = clampf(position.x, b.position.x, b.position.x + b.size.x)
	position.y = clampf(position.y, b.position.y, b.position.y + b.size.y)

	if sprite:
		if facing.x < -0.1:
			sprite.flip_h = true
		elif facing.x > 0.1:
			sprite.flip_h = false
		# подсветка при оглушении
		sprite.modulate = Color(1.0, 0.6, 0.6) if stun > 0.0 else Color.WHITE