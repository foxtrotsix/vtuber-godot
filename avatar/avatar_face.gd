class_name AvatarFace
extends Node3D
## Drives Azila's layered face. "left"/"right" mean the viewer's side of the screen.

var eyes: Array[ShaderMaterial] = []
var mouth: ShaderMaterial
var skeleton: Skeleton3D

func _ready() -> void:
	var model: Node3D = load("res://avatar/azila.glb").instantiate()
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	var body := model.find_child("Azila", true, false) as MeshInstance3D
	for i in body.mesh.get_surface_count():
		var src := body.mesh.surface_get_material(i) as BaseMaterial3D
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if src.resource_name == "FaceSkin":
			m.albedo_texture = load("res://avatar/face_skin.png")
		else:
			m.albedo_texture = src.albedo_texture
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		body.set_surface_override_material(i, m)
	var raw := FileAccess.get_file_as_bytes("res://avatar/lids.bin").to_float32_array()
	for i in 2:
		var side: String = ["left", "right"][i]
		var img := Image.create_empty(680, 1, false, Image.FORMAT_RGF)
		for x in 680:
			img.set_pixel(x, 0, Color(raw[i * 1360 + x], raw[i * 1360 + 680 + x], 0))
		var m := _layer("res://avatar/eye.gdshader")
		m.set_shader_parameter("lids", ImageTexture.create_from_image(img))
		m.set_shader_parameter("iris", load("res://avatar/iris_%s.png" % side))
		m.set_shader_parameter("lash_upper", load("res://avatar/lash_upper_%s.png" % side))
		m.set_shader_parameter("lash_lower", load("res://avatar/lash_lower_%s.png" % side))
		m.set_shader_parameter("iris_center", Vector2([382.0, 308.0][i], 265.0))
		m.set_shader_parameter("outer", [-1.0, 1.0][i])
		eyes.append(m)
		_use(model, ["EyeLeftView", "EyeRightView"][i], m)
	mouth = _layer("res://avatar/mouth.gdshader")
	_use(model, "Mouth", mouth)

func _layer(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m

func _use(model: Node, mesh_name: String, m: Material) -> void:
	(model.find_child(mesh_name, true, false) as MeshInstance3D).set_surface_override_material(0, m)

func set_eye(i: int, blink: float, look := Vector2.ZERO, smile := 0.0, wide := 0.0) -> void:
	eyes[i].set_shader_parameter("blink", blink)
	eyes[i].set_shader_parameter("look", look)
	eyes[i].set_shader_parameter("smile", smile)
	eyes[i].set_shader_parameter("wide", wide)

func set_mouth(open: float, width := 1.0, smile := 0.35, round_shape := 0.0) -> void:
	mouth.set_shader_parameter("jaw_open", open)
	mouth.set_shader_parameter("width", width)
	mouth.set_shader_parameter("smile", smile)
	mouth.set_shader_parameter("round_shape", round_shape)
