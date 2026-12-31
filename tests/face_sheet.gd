extends SceneTree
## Renders expression samples to the directory given after "--".
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var vp := SubViewport.new()
	vp.size = Vector2i(640, 640)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.75, 0.85, 0.9)
	vp.add_child(env)
	var face := AvatarFace.new()
	vp.add_child(face)
	var cam := Camera3D.new()
	cam.fov = 20
	vp.add_child(cam)
	var z := Vector2.ZERO
	# name: [blink L, blink R, look, eye smile, open, width, smile, round, yaw]
	var shots := {
		"01_neutral": [0, 0, z, 0, 0, .7, .6, 0, 0], "02_original": [0, 0, z, 0, .85, 1.15, .1, 0, 0],
		"03_half": [.5, .5, z, 0, 0, .7, .6, 0, 0], "04_closed": [1, 1, z, 0, 0, .7, .6, 0, 0],
		"05_wink": [1, 0, z, .3, .5, 1.1, .6, 0, 0], "06_look_left": [0, 0, Vector2(-1, 0), 0, 0, .7, .6, 0, 0],
		"07_look_ur": [0, 0, Vector2(.8, .8), 0, 0, .7, .6, 0, 0], "08_A": [0, 0, z, 0, 1, .95, .1, .3, 0],
		"09_I": [0, 0, z, 0, .22, 1.2, .5, 0, 0], "10_U": [0, 0, z, 0, .28, .38, 0, 1, 0],
		"11_E": [0, 0, z, 0, .5, 1.05, .3, 0, 0], "12_O": [0, 0, z, 0, .75, .55, 0, 1, 0],
		"13_sad": [.25, .25, Vector2(0, -.5), 0, 0, .7, -.7, 0, 0], "14_yaw30": [0, 0, z, 0, .5, 1, .4, 0, 30],
		"15_yaw-45": [.0, .0, z, 0, .5, 1, .4, 0, -45], "16_body": [0, 0, z, 0, 0, .7, .6, 0, 0],
	}
	for k: String in shots:
		var s: Array = shots[k]
		face.set_eye(0, s[0], s[2], s[3])
		face.set_eye(1, s[1], s[2], s[3])
		face.set_mouth(s[4], s[5], s[6], s[7])
		var body := k == "16_body"
		var c := Vector3(0, 0, 0) if body else Vector3(0, .46, .1)
		cam.position = c + Vector3(0, 0, 6.2 if body else 1.75).rotated(Vector3.UP, deg_to_rad(s[8]))
		cam.look_at(c)
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("%s/g_%s.png" % [out, k])
	quit()
