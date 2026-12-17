# Clouds3D — объёмный слой полупрозрачных 3D-облаков высоко над баскетбольной
# площадкой, которые медленно плывут по летнему небу и бесшовно зацикливаются.
class_name Clouds3D
extends Node3D

@export var cloud_count: int = 12
@export var wind_velocity: Vector3 = Vector3(1.1, 0.0, 0.35)
@export var bounds_x: float = 48.0

var _clouds: Array[Node3D] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7719
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.99, 0.97, 0.78)
	mat.emission_enabled = true
	mat.emission = Color(0.96, 0.97, 1.0)
	mat.emission_energy_multiplier = 0.35
	mat.roughness = 1.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 1.6
	puff_mesh.height = 3.2

	for i in cloud_count:
		var cluster := Node3D.new()
		cluster.name = "Cloud_%d" % i
		cluster.position = Vector3(
			_rng.randf_range(-bounds_x, bounds_x),
			_rng.randf_range(9.5, 15.5),
			_rng.randf_range(-34.0, -10.0)
		)
		var puffs: int = _rng.randi_range(3, 5)
		var half_puffs: float = float(puffs) * 0.5
		for j in puffs:
			var mi := MeshInstance3D.new()
			mi.mesh = puff_mesh
			mi.material_override = mat
			mi.position = Vector3(
				(float(j) - half_puffs) * 1.65 + _rng.randf_range(-0.3, 0.3),
				_rng.randf_range(-0.25, 0.35),
				_rng.randf_range(-0.8, 0.8)
			)
			mi.scale = Vector3(
				_rng.randf_range(1.2, 1.9),
				_rng.randf_range(0.45, 0.72),
				_rng.randf_range(0.95, 1.45)
			)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cluster.add_child(mi)
		add_child(cluster)
		_clouds.append(cluster)


func _process(delta: float) -> void:
	for c in _clouds:
		c.position += wind_velocity * delta
		if c.position.x > bounds_x:
			c.position.x = -bounds_x
