extends SceneTree
## Feeds synthetic tracker packets to the rig and saves one picture per pose.
var rig := AvatarRig.new()

func _initialize() -> void:
	run.call_deferred()

## Arm targets are given as seen on screen (+x right, +y up, +z to the viewer).
static func packet(l_up: Vector3, l_fore: Vector3, r_up: Vector3, r_fore: Vector3, bend: float, euler: Vector3, blend := {}, palm := Vector3.BACK) -> Dictionary:
	var pose := {"0": [0, 0, 0, 1], "7": [.07, -.62, 0, 1], "8": [-.07, -.62, 0, 1]}
	var hands := {}
	for k in 2: # 0 = user's left = screen left
		var sh := Vector3(-.17 if k == 0 else .17, .45, 0)
		var el := sh + (l_up if k == 0 else r_up).normalized() * .28
		var dir := (l_fore if k == 0 else r_fore).normalized()
		var wr := el + dir * .25
		for e: Array in [[11, sh], [13, el], [15, wr]]:
			pose[str(e[0] + k)] = [-e[1].x, -e[1].y, -e[1].z, 1.0]
		if bend < 0:
			continue
		var n := (palm - dir * palm.dot(dir)).normalized() # palm faces n
		var side: Vector3 = dir.cross(n) * (1.0 if k == 0 else -1.0) # toward the thumb
		var pts: Array = []
		pts.resize(21)
		pts[0] = wr
		for f in 5:
			var p: Vector3 = wr + dir * (.03 if f == 0 else .09) + side * [.03, .03, .01, -.01, -.03][f]
			var d: Vector3 = (dir + side).normalized() if f == 0 else dir
			for j in 4:
				pts[1 + f * 4 + j] = p
				d = d.rotated(d.cross(n).normalized(), bend * (.4 if f == 0 else 1.0))
				p += d * .03
		hands["left" if k == 0 else "right"] = pts.map(func(v: Vector3) -> Array: return [-v.x, -v.y, -v.z])
	var b := {}
	for n: String in ["eyeBlinkLeft", "eyeBlinkRight", "eyeLookInLeft", "eyeLookOutRight", "eyeLookOutLeft", "eyeLookInRight", "eyeLookUpLeft", "eyeLookUpRight", "eyeLookDownLeft", "eyeLookDownRight", "mouthSmileLeft", "mouthSmileRight", "mouthFrownLeft", "mouthFrownRight", "mouthPucker", "mouthFunnel", "jawOpen"]:
		b[n] = blend.get(n, 0.0)
	var r := Basis.from_euler(euler) # as the camera sees the user, not mirrored
	return {"face": {"m": [r.x.x, r.y.x, r.z.x, 0, r.x.y, r.y.y, r.z.y, 0, r.x.z, r.y.z, r.z.z, 0], "b": b}, "pose": pose, "hands": hands, "arms": {"left": true, "right": true}}

## move: head offset in cm as seen on screen; turn/tilt: shoulder line; raise: shoulders up in m (left, right on screen)
func body(move: Vector3, turn := 0.0, tilt := 0.0, raise := Vector2.ZERO) -> Dictionary:
	var p := packet(Vector3.LEFT * .3 + Vector3.DOWN, Vector3.DOWN, Vector3.RIGHT * .3 + Vector3.DOWN, Vector3.DOWN, -1, Vector3.ZERO)
	p.face.m[3] = -move.x
	p.face.m[7] = move.y
	p.face.m[11] = move.z
	for k in 2:
		var s := -1.0 if k == 0 else 1.0
		var v := Vector3(.17 * s, 0, 0).rotated(Vector3.BACK, tilt).rotated(Vector3.UP, turn) + Vector3(0, .45 + (raise.x if k == 0 else raise.y), 0)
		p.pose[str(11 + k)] = [-v.x, -v.y, -v.z, 1.0]
	return p

func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var vp := SubViewport.new()
	vp.size = Vector2i(900, 640)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(.75, .85, .9)
	vp.add_child(env)
	vp.add_child(rig)
	rig.set_process(false)
	var cam := Camera3D.new()
	cam.fov = 20
	cam.position = Vector3(0, .1, 5.0)
	vp.add_child(cam)
	var L := Vector3.LEFT
	var R := Vector3.RIGHT
	var U := Vector3.UP
	var D := Vector3.DOWN
	var F := Vector3.BACK # toward the viewer
	var z := Vector3.ZERO
	var shots := {
		"01_idle": {}, "02_T": packet(L, L, R, R, 0, z, {}, D),
		"03_wave_right": packet(L * .5 + D, D, R + D * .6, U + R * .2, 0, z, {"jawOpen": .3, "mouthSmileLeft": .8, "mouthSmileRight": .8}),
		"04_both_up": packet(L + D * .3, U, R + D * .3, U, 0, z),
		"05_fists": packet(L + D * .6, U, R + D * .6, U, 1.3, z),
		"06_hands_front": packet(L * .3 + D, F + R * .4 + U * .3, R * .3 + D, F + L * .4 + U * .3, .3, z, {}, D),
		"07_high": packet(L + U, U, R + U, U, 0, z),
		"08_head_yaw": packet(D, D, D, D, -1, Vector3(0, .5, 0), {"eyeLookOutLeft": .5, "eyeLookInRight": .5}),
		"09_head_pitch": packet(D, D, D, D, -1, Vector3(.35, 0, 0)),
		"10_head_roll": packet(D, D, D, D, -1, Vector3(0, 0, .35), {"eyeBlinkLeft": .9}),
		"11_touch_face": packet(L + D, U + R * .8, R + D, U + L * .8, .2, z),
		"13_lean_right": body(Vector3(18, -2, 0), 0, -.2), "14_lean_left": body(Vector3(-18, -2, 0), 0, .2),
		"15_forward": body(Vector3(0, -4, 20)), "16_back": body(Vector3(0, 0, -14)),
		"17_turn": body(z, .6), "18_shrug": body(z, 0, 0, Vector2(.07, .07)), "19_shrug_one": body(z, 0, 0, Vector2(0, .07)),
		"20_crouch": body(Vector3(0, -15, 0)),
		"12_clap": packet(L * .2 + D, F * .4 + R + U * .5, R * .2 + D, F * .4 + L + U * .5, 0, z),
	}
	for k: String in shots:
		if shots[k]:
			for i in 3:
				rig.apply(shots[k])
		if shots[k]:
			rig.hand_age = {"Left": 99.0, "Right": 99.0}
		for i in 60 if shots[k] else 1:
			if shots[k]:
				rig.apply(shots[k])
			rig._process(1.0 / 30)
		if k == "17_turn": # catch the cloth in motion
			for i in 5:
				rig.apply(body(Vector3(-20, 0, 0), -.6))
				rig._process(1.0 / 30)
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			vp.get_texture().get_image().save_png("%s/p_21_moving.png" % out)
			for i in 60:
				rig.apply(shots[k])
				rig._process(1.0 / 30)
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("%s/p_%s.png" % [out, k])
	quit()
