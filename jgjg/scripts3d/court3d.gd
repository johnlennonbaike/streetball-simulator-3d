# 3D-площадка: большое тёмное основание, пол с текстурой разметки, кольцо
# (щит, дужка, сетка, столб). Геометрия согласована с логикой матча.
class_name Court3D
extends Node3D

const HOOP := Vector3(0.0, 3.05, -8.0)
const ARC_RADIUS := 6.75

var arc_mat: StandardMaterial3D = null
var _arc_nodes: Array[MeshInstance3D] = []


func _ready() -> void:
	_build_ground()
	_build_floor()
	_build_hoop()
	_build_arc_indicator()


func _build_ground() -> void:
	var g := PlaneMesh.new()
	g.size = Vector2(120.0, 120.0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.10, 0.11, 0.13)
	var mi := MeshInstance3D.new()
	mi.mesh = g
	mi.material_override = gm
	mi.position = Vector3(0, -0.02, 0)
	add_child(mi)


func _build_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(15.0, 16.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/generated/court_top.png")
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.position = Vector3(0, 0, -0.25)
	add_child(mi)


func _build_hoop() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.95)
	var orange := StandardMaterial3D.new()
	orange.albedo_color = Color(1.0, 0.42, 0.12)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.16, 0.16, 0.18)

	# столб
	var pole := BoxMesh.new()
	pole.size = Vector3(0.12, 3.7, 0.12)
	_part(pole, dark, Vector3(0, 1.85, -9.0))
	# рука крепления
	var arm := BoxMesh.new()
	arm.size = Vector3(0.1, 0.1, 0.55)
	_part(arm, dark, Vector3(0, 3.5, -8.72))
	# щит
	var board := BoxMesh.new()
	board.size = Vector3(1.8, 1.05, 0.06)
	_part(board, white, Vector3(0, 3.35, -8.6))
	# дужка
	var rim := TorusMesh.new()
	rim.inner_radius = 0.19
	rim.outer_radius = 0.24
	_part(rim, orange, HOOP)
	# сетка
	var net := CylinderMesh.new()
	net.top_radius = 0.21
	net.bottom_radius = 0.13
	net.height = 0.45
	_part(net, white, Vector3(0, 2.82, -8.0))


func _part(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


# Строит световую линию трёхочковой дуги вокруг проекции кольца (0, 0.02, -8.0).
# Когда мяч нужно вывести (is_ball_cleared == false) — дуга горит КРАСНЫМ,
# когда мяч выведен за дугу (is_ball_cleared == true) — дуга становится ЗЕЛЁНОЙ.
func _build_arc_indicator() -> void:
	arc_mat = StandardMaterial3D.new()
	arc_mat.albedo_color = Color(0.2, 0.95, 0.45, 0.85)
	arc_mat.emission_enabled = true
	arc_mat.emission = Color(0.2, 0.95, 0.45)
	arc_mat.emission_energy_multiplier = 1.6
	arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var segments: int = 28
	var seg_len: float = (PI * ARC_RADIUS) / float(segments) * 0.92
	var box := BoxMesh.new()
	box.size = Vector3(seg_len, 0.02, 0.11)
	for i in segments:
		var t0: float = (float(i) + 0.5) / float(segments) * PI
		var x: float = cos(t0) * ARC_RADIUS
		var z: float = HOOP.z + sin(t0) * ARC_RADIUS
		if absf(x) > 7.2:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = arc_mat
		mi.position = Vector3(x, 0.015, z)
		mi.rotation.y = -t0 + PI * 0.5
		add_child(mi)
		_arc_nodes.append(mi)


func set_arc_cleared(cleared: bool) -> void:
	if arc_mat == null:
		return
	var col: Color = Color(0.2, 0.95, 0.45, 0.85) if cleared else Color(1.0, 0.22, 0.22, 0.92)
	arc_mat.albedo_color = col
	arc_mat.emission = Color(col.r, col.g, col.b)