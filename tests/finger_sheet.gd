extends SceneTree
## Applies finger angles from real hand photos (hands.json) to raised hands and saves close-ups.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/hands.json"))
	var vp := SubViewport.new()
	vp.size = Vector2i(560, 480)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var rig := AvatarRig.new()
	vp.add_child(rig)
	rig.set_process(false)
	var cam := Camera3D.new()
	cam.fov = 12
	vp.add_child(cam)
	var sheet = load("res://tests/pose_sheet.gd")
	for k: String in data:
		var pts: Array[Vector3] = []
		for p: Array in data[k]:
			pts.append(AvatarRig.to_model(p))
		for yaw: float in [0.0, 50.0]:
			for i in 50:
				rig.apply(sheet.packet(Vector3(-1, -.3, 0), Vector3.UP, Vector3(1, -.3, 0), Vector3.UP, 0, Vector3.ZERO))
				rig._apply_fingers("Left", pts)
				rig._process(1.0 / 30)
			var c := rig.skel.get_bone_global_pose(rig.skel.find_bone("LeftMiddleProximal")).origin
			cam.position = c + Vector3(0, 0, 1.5).rotated(Vector3.UP, deg_to_rad(yaw))
			cam.look_at(c)
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			vp.get_texture().get_image().save_png("%s/f_%s_%d.png" % [out, k, yaw])
	quit()
