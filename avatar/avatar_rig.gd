class_name AvatarRig
extends Node3D
## Turns tracker packets into Azila's pose. The result is a mirror image:
## the user's left side drives the side shown on the left of the screen (bones named "Right").

const FINGERS := {"Thumb": [1, 2, 3, 4], "Index": [5, 6, 7, 8], "Middle": [9, 10, 11, 12],
	"Ring": [13, 14, 15, 16], "Little": [17, 18, 19, 20]}
const PARTS: Array[String] = ["Proximal", "Intermediate", "Distal"]
## Joint angles MediaPipe reports for [open hand, fist], per joint, measured on photos.
const BEND_RANGE := {"Index": [[.42, .90], [.40, 1.45], [.25, 1.0]], "Middle": [[.56, 1.02], [.28, 1.45], [.28, 1.3]],
	"Ring": [[.72, 1.12], [.15, 1.35], [.30, 1.15]], "Little": [[.78, 1.05], [.38, 1.20], [.38, 1.4]]}
const BEND_FULL := [1.45, 1.75, 1.25] # Azila's fist
const SMOOTH_RATES := [70.0, 45.0, 30.0, 20.0, 13.0] # light to heavy
const LOST_AFTER := 0.4
const CLOSE_TIME := 0.07 # seconds for the lid animation
const OPEN_TIME := 0.12

var face := AvatarFace.new()
var skel: Skeleton3D
var rest := {}      # bone -> global rest rotation
var rest_pos := {}  # bone -> global rest position
var turn := {}      # bone -> current rotation away from rest, in model space
var goal := {}      # bone -> wanted rotation
var curl := {}      # finger bone -> [current, goal] angle
var axis := {}      # finger bone -> curl axis in model space

var neutral := Quaternion.IDENTITY
var neutral_blink := [0.0, 0.0]
var blink_sensitivity := 0.20 # rise above the open-eye level that counts as closed; lower = easier
var shut := [false, false]
var shut_age := [9.0, 9.0]
var face_frames := 0
var face_age := 99.0
var arm_age := {"Left": 99.0, "Right": 99.0}
var hand_age := {"Left": 99.0, "Right": 99.0}
var raw_head := Quaternion.IDENTITY
var raw_blink := [0.0, 0.0]

var blink := [0.0, 0.0]
var look := Vector2.ZERO
var look_goal := Vector2.ZERO
var eye_smile := 0.0
var eye_smile_goal := 0.0
var mouth := [0.0, .7, .6, 0.0]
var mouth_goal := [0.0, .7, .6, 0.0]
# Body: lean is (pitch, yaw, roll); shrug is [screen-right, screen-left] shoulder.
var lean := Vector3.ZERO
var lean_goal := Vector3.ZERO
var shift := Vector3.ZERO
var shift_goal := Vector3.ZERO
var shrug := {"Left": 0.0, "Right": 0.0}
var shrug_goal := {"Left": 0.0, "Right": 0.0}
var raw_place := Vector3.ZERO      # face position in cm, mirrored
var raw_shoulders := Vector2.ZERO  # yaw, roll of the shoulder line
var raw_neck := {"Left": 0.0, "Right": 0.0} # ear-to-shoulder height in m
var neutral_place := Vector3.ZERO
var neutral_shoulders := Vector2.ZERO
var neutral_neck := {"Left": 0.0, "Right": 0.0}
var shoulders_known := false
var torso_age := 99.0
var springs := {} # bone -> {dir, len, tip, old, stiff, limit}
var smoothing := 2 # index into SMOOTH_RATES
var mid := {}       # first smoothing stage of `goal`
var mid_curl := {}
var idle_blink := 2.0
var clock := 0.0

func _ready() -> void:
	add_child(face)
	skel = face.skeleton
	for i in skel.get_bone_count():
		var b := skel.get_bone_name(i)
		var g := skel.get_bone_global_rest(i)
		rest[b] = g.basis.get_rotation_quaternion()
		rest_pos[b] = g.origin
		turn[b] = Quaternion.IDENTITY
		goal[b] = Quaternion.IDENTITY
	for i in skel.get_bone_count():
		var b := skel.get_bone_name(i)
		if b.begins_with("Skirt") or b.begins_with("Scarf"):
			_add_spring(b)
	for side: String in ["Left", "Right"]:
		for f: String in FINGERS:
			for p in 3:
				var b: String = side + f + PARTS[p]
				var tip: Vector3 = rest_pos[side + f + PARTS[p + 1]] if p < 2 else Vector3.INF
				var dir: Vector3 = (tip - rest_pos[b]).normalized() if p < 2 else (rest_pos[b] - rest_pos[side + f + PARTS[1]]).normalized()
				var toward := Vector3(0, -.6, -1) if f == "Thumb" else Vector3.DOWN
				axis[b] = dir.cross(toward).normalized()
				curl[b] = [0.2, 0.2]
		_rest_arm(side)
		for b: String in [side + "UpperArm", side + "LowerArm", side + "Hand"]:
			turn[b] = goal[b]

func _add_spring(b: String) -> void:
	var length := .24
	var dir := Vector3.DOWN
	var child := b.left(-1) + "B"
	if b.begins_with("Skirt") and b.ends_with("A") and rest_pos.has(child):
		dir = (rest_pos[child] - rest_pos[b]).normalized()
	elif b.begins_with("Skirt"):
		dir = (rest_pos[b] - rest_pos[b.left(-1) + "A"]).normalized()
	var tip: Vector3 = rest_pos[b] + dir * length
	var stiff := 75.0 if b.begins_with("Scarf") else 95.0
	var limit := .11 if b.begins_with("Scarf") else .22
	springs[b] = {"dir": dir, "len": length, "tip": tip, "vel": Vector3.ZERO, "stiff": stiff, "limit": limit,
		"hang": .2 if b.begins_with("Scarf") else .5}

func calibrate() -> void:
	neutral_place = raw_place
	neutral_shoulders = raw_shoulders
	neutral_neck = raw_neck.duplicate()
	neutral = raw_head
	for i in 2:
		neutral_blink[i] = minf(raw_blink[i], .4)

# --- input -------------------------------------------------------------------

func apply(packet: Dictionary) -> void:
	if packet.get("face"):
		_apply_face(packet.face)
	var pose: Variant = packet.get("pose")
	var hands: Dictionary = packet.get("hands", {})
	for user_side: String in ["left", "right"]:
		var side := "Right" if user_side == "left" else "Left"
		var hand: Variant = hands.get(user_side)
		var seen: bool = pose and packet.get("arms", {}).get(user_side, false)
		if seen:
			_apply_arm(side, pose, 0 if user_side == "left" else 1)
		if hand and seen:
			_apply_hand(side, hand)
	if pose:
		_apply_chest(pose)

static func to_model(p: Array) -> Vector3:
	return Vector3(-p[0], -p[1], -p[2])

func _apply_face(f: Dictionary) -> void:
	face_age = 0.0
	var m: Array = f.m
	var basis_cam := Basis(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]))
	var q := basis_cam.orthonormalized().get_rotation_quaternion()
	raw_place = Vector3(-m[3], m[7], m[11])
	raw_head = Quaternion(q.x, -q.y, -q.z, q.w) # mirrored left-right
	var b: Dictionary = f.b
	raw_blink = [b.eyeBlinkLeft, b.eyeBlinkRight]
	face_frames += 1
	if face_frames == 20:
		calibrate()
	var e := (neutral.inverse() * raw_head).get_euler(EULER_ORDER_YXZ)
	e.x = clampf(e.x, -.42, .42)
	e.y = clampf(e.y, -.7, .7)
	e.z = clampf(e.z, -.42, .42)
	goal["Head"] = Quaternion.from_euler(e)

	_update_blink()
	look_goal = Vector2(
		(b.eyeLookInLeft + b.eyeLookOutRight - b.eyeLookOutLeft - b.eyeLookInRight) * .75,
		(b.eyeLookUpLeft + b.eyeLookUpRight - b.eyeLookDownLeft - b.eyeLookDownRight) * .6
	).clamp(-Vector2.ONE, Vector2.ONE)

	var smile: float = (b.mouthSmileLeft + b.mouthSmileRight) * .5
	var frown: float = (b.mouthFrownLeft + b.mouthFrownRight) * .5
	var pucker: float = clampf(maxf(b.mouthPucker - .25, b.mouthFunnel * 1.3), 0, 1)
	var open := clampf((b.jawOpen - .04) / .5, 0, 1)
	eye_smile_goal = smile * .8
	mouth_goal = [open, clampf(lerpf(.72, 1.15, maxf(smile, open * .6)) - pucker * .5, .36, 1.2),
		clampf(.45 + smile * .5 - frown * 2.2, -1, 1), pucker]

## Each eye is simply open or closed. Closing needs a higher level than staying closed,
## so a value resting near the limit cannot flicker.
func _update_blink() -> void:
	var rise := [raw_blink[0] - neutral_blink[0], raw_blink[1] - neutral_blink[1]]
	for i in 2:
		var limit := blink_sensitivity * (.65 if shut[i] else 1.0)
		# A wink drags the other lid along a little; ignore that weaker echo.
		var closed: bool = rise[i] > limit and rise[i] > rise[1 - i] * .5
		if closed:
			shut_age[i] = 0.0
		shut[i] = closed or shut_age[i] < CLOSE_TIME + .03 # let the lid reach the bottom

func _apply_chest(pose: Dictionary) -> void:
	if pose["11"][3] < .6 or pose["12"][3] < .6:
		return
	torso_age = 0.0
	var across := to_model(pose["12"]) - to_model(pose["11"]) # toward +X
	raw_shoulders = Vector2(atan2(-across.z, across.x), atan2(across.y, across.x))
	var ears := (to_model(pose["7"]) + to_model(pose["8"])) * .5
	raw_neck = {"Left": ears.y - to_model(pose["12"]).y, "Right": ears.y - to_model(pose["11"]).y}
	if not shoulders_known:
		shoulders_known = true
		neutral_shoulders = raw_shoulders
		neutral_neck = raw_neck.duplicate()

## Combines where the head went with how the shoulders turned.
func _aim_body() -> void:
	var move := Vector3.ZERO
	if face_age < LOST_AFTER:
		move = raw_place - neutral_place
	var sh := Vector2.ZERO
	shrug_goal = {"Left": 0.0, "Right": 0.0}
	if torso_age < LOST_AFTER:
		sh = raw_shoulders - neutral_shoulders
		sh.x = signf(sh.x) * maxf(absf(sh.x) - .06, 0.0) # shoulder depth is noisy
		for side: String in shrug_goal:
			shrug_goal[side] = clampf((neutral_neck[side] - raw_neck[side] - .015) / .06, 0, 1)
	lean_goal = Vector3(
		clampf(atan2(move.z, 50.0) * .9, -.22, .38),
		clampf(sh.x * .75, -.5, .5),
		clampf(sh.y * .5 - atan2(move.x, 50.0) * .6, -.38, .38))
	shift_goal = Vector3(clampf(move.x * .0045, -.10, .10), clampf(move.y * .004, -.06, .03), 0)

func _apply_arm(side: String, pose: Dictionary, offset: int) -> void:
	var shoulder: Array = pose[str(11 + offset)]
	var elbow: Array = pose[str(13 + offset)]
	var wrist: Array = pose[str(15 + offset)]
	arm_age[side] = 0.0
	var up := to_model(elbow) - to_model(shoulder)
	var fore := to_model(wrist) - to_model(elbow)
	up.z *= .8 # depth from one camera is noisy
	fore.z *= .8
	_aim_arm(side, up.normalized(), fore.normalized())

func _rest_arm(side: String) -> void:
	var s := 1.0 if side == "Left" else -1.0
	var body := body_turn(1.0)
	_aim_arm(side, body * Vector3(.62 * s, -.78, .06).normalized(), body * Vector3(.42 * s, -.88, .22).normalized())
	_relax_hand(side)

func _relax_hand(side: String) -> void:
	goal[side + "Hand"] = goal[side + "LowerArm"]
	for f: String in FINGERS:
		for p in 3:
			curl[side + f + PARTS[p]][1] = .12 if f == "Thumb" else .28

## Rotation of the torso at a given height: 0 = hips, 1 = upper chest.
func body_turn(part: float) -> Quaternion:
	return Quaternion.from_euler(lean * part)

func _aim_arm(side: String, up: Vector3, fore: Vector3) -> void:
	# Clearance is judged relative to the chest, which may be leaning or turned.
	var body := body_turn(1.0)
	up = body.inverse() * up
	fore = body.inverse() * fore
	var s := 1.0 if side == "Left" else -1.0
	# The dress and scarf are wide: keep the upper arm out of them.
	var least := lerpf(.25, .55, clampf(-up.y, 0, 1))
	if up.x * s < least:
		up.x = least * s
		up = up.normalized()
	var a: Vector3 = rest_pos[side + "UpperArm"]
	var len_up: float = a.distance_to(rest_pos[side + "LowerArm"])
	var len_fore: float = rest_pos[side + "LowerArm"].distance_to(rest_pos[side + "Hand"])
	for i in 24: # swing the arm forward until the hand clears the head, scarf and dress
		var elbow := a + up * len_up
		if not (_inside(elbow + fore * len_fore) or _inside(elbow + fore * (len_fore + .15))):
			break
		fore = (fore + Vector3(.04 * s, 0, .16)).normalized()
		up = (up + Vector3(.02 * s, 0, .07)).normalized()
	up = body * up
	fore = body * fore
	var r_up: Vector3 = (rest_pos[side + "LowerArm"] - a).normalized()
	var r_fore: Vector3 = (rest_pos[side + "Hand"] - rest_pos[side + "LowerArm"]).normalized()
	var q := _arc(r_up, up)
	goal[side + "UpperArm"] = q
	goal[side + "LowerArm"] = _arc(q * r_fore, fore) * q

## Rough volumes of the head, the scarf around the shoulders, and the dress.
static func _inside(p: Vector3) -> bool:
	return ((p - Vector3(0, .58, 0)) / Vector3(.36, .42, .42)).length() < 1.0 \
		or ((p - Vector3(0, .12, 0)) / Vector3(.42, .28, .37)).length() < 1.0 \
		or ((p - Vector3(0, -.22, 0)) / Vector3(.37, .64, .40)).length() < 1.0

static func _arc(from: Vector3, to: Vector3) -> Quaternion:
	if from.dot(to) < -.9995:
		return Quaternion(Vector3.UP, PI)
	return Quaternion(from, to).normalized()

func _apply_hand(side: String, pts: Array) -> void:
	hand_age[side] = 0.0
	var v: Array[Vector3] = []
	for p: Array in pts:
		v.append(to_model(p))
	var s := 1.0 if side == "Left" else -1.0
	var along := (v[9] - v[0]).normalized()
	var normal := along.cross(v[17] - v[5]).normalized()
	if not normal.is_normalized():
		return
	var now := Basis(along, normal, along.cross(normal))
	var base := Basis(Vector3(s, 0, 0), Vector3(0, s, 0), Vector3(0, 0, 1))
	var q := (now * base.transposed()).orthonormalized().get_rotation_quaternion()
	var fore: Quaternion = goal[side + "LowerArm"]
	var bone_dir: Vector3 = (rest_pos[side + "Hand"] - rest_pos[side + "LowerArm"]).normalized()
	# Let the forearm carry half of the palm's twist, as a real one does.
	var local := (fore.inverse() * q).normalized()
	if local.w < 0:
		local = -local
	var tw := Quaternion(0, 0, 0, 1)
	var proj := bone_dir * Vector3(local.x, local.y, local.z).dot(bone_dir)
	if absf(local.w) + proj.length() > .01:
		tw = Quaternion(proj.x, proj.y, proj.z, local.w).normalized()
	var tw_angle := wrapf(tw.get_angle(), -PI, PI)
	if absf(tw_angle) > 1.9: # beyond a real wrist's reach: a misread palm
		tw = Quaternion.IDENTITY.slerp(tw, 1.9 / absf(tw_angle))
	var swing := (local * tw.inverse()).normalized()
	var swing_angle := swing.get_angle()
	if swing_angle > 1.1:
		swing = Quaternion.IDENTITY.slerp(swing, 1.1 / swing_angle)
	goal[side + "LowerArm"] = (fore * Quaternion.IDENTITY.slerp(tw, .5)).normalized()
	goal[side + "Hand"] = (fore * swing * tw).normalized()
	_apply_fingers(side, v)

func _apply_fingers(side: String, v: Array[Vector3]) -> void:
	for f: String in FINGERS:
		var j: Array = FINGERS[f]
		var chain := [v[0], v[j[0]], v[j[1]], v[j[2]], v[j[3]]]
		var bend := [0.0, 0.0, 0.0]
		for p in 3:
			var d0: Vector3 = chain[p + 1] - chain[p]
			var d1: Vector3 = chain[p + 2] - chain[p + 1]
			bend[p] = d0.angle_to(d1)
		if f == "Thumb":
			var fold := clampf((bend[1] + bend[2] - .75) / 1.1, 0, 1)
			bend = [fold * .55, fold * .8, fold * .9]
		else:
			for p in 3:
				var span: Array = BEND_RANGE[f][p]
				bend[p] = clampf((bend[p] - span[0]) / (span[1] - span[0]), 0, 1)
			# Finger joints move together; the middle one is read most reliably.
			var lead: float = bend[1]
			bend = [lerpf(bend[0], lead, .35) * BEND_FULL[0], lead * BEND_FULL[1], lerpf(bend[2], lead, .6) * BEND_FULL[2]]
		for p in 3:
			curl[side + f + PARTS[p]][1] = bend[p]

# --- output ------------------------------------------------------------------

func _process(delta: float) -> void:
	clock += delta
	for i in 2:
		shut_age[i] += delta
	face_age += delta
	torso_age += delta
	if face_age > LOST_AFTER:
		_idle_face(delta)
	for side: String in ["Left", "Right"]:
		arm_age[side] += delta
		hand_age[side] += delta
		if arm_age[side] > LOST_AFTER:
			_rest_arm(side)
		elif hand_age[side] > LOST_AFTER:
			_relax_hand(side)
	var fast := 1.0 - exp(-14.0 * delta)
	var soft := 1.0 - exp(-SMOOTH_RATES[smoothing] * delta)
	var slow := 1.0 - exp(-4.0 * delta)
	# Two stages in a row: motion eases in and out instead of jerking at every camera frame.
	for b: String in goal:
		var lost: bool = (b.begins_with("Left") and arm_age.Left > LOST_AFTER) or (b.begins_with("Right") and arm_age.Right > LOST_AFTER)
		var k := minf(slow * 2.0, soft) if lost else soft
		mid[b] = mid.get(b, turn[b]).slerp(goal[b], k).normalized()
		turn[b] = turn[b].slerp(mid[b], k).normalized()
	for b: String in curl:
		mid_curl[b] = lerpf(mid_curl.get(b, curl[b][0]), curl[b][1], soft)
		curl[b][0] = lerpf(curl[b][0], mid_curl[b], soft)
	_aim_body()
	var sway := 1.0 - exp(-10.0 * delta)
	lean = lean.lerp(lean_goal, sway)
	shift = shift.lerp(shift_goal, sway)
	for side: String in shrug:
		shrug[side] = lerpf(shrug[side], shrug_goal[side], sway)
	_pose_bones(delta)

	look = look.lerp(look_goal, fast)
	eye_smile = lerpf(eye_smile, eye_smile_goal, fast)
	for i in 2:
		blink[i] = move_toward(blink[i], 1.0 if shut[i] else 0.0, delta / (CLOSE_TIME if shut[i] else OPEN_TIME))
		face.set_eye(i, smoothstep(0.0, 1.0, blink[i]), look, eye_smile)
	for i in 4:
		mouth[i] = lerpf(mouth[i], mouth_goal[i], 1.0 - exp(-24.0 * delta))
	face.set_mouth(mouth[0], mouth[1], mouth[2], mouth[3])

func _idle_face(delta: float) -> void:
	goal["Head"] = Quaternion.from_euler(Vector3(0, sin(clock * .5) * .04, sin(clock * .37) * .03))
	mouth_goal = [0.0, .7, .6, 0.0]
	look_goal = Vector2.ZERO
	eye_smile_goal = 0.0
	idle_blink -= delta
	if idle_blink < -.12:
		idle_blink = randf_range(2.0, 5.0)
	shut = [idle_blink < 0.0, idle_blink < 0.0]

const TORSO := {"Hips": .12, "Spine": .4, "Chest": .72, "UpperChest": 1.0}

func _pose_bones(delta: float) -> void:
	var breath := sin(clock * 1.6)
	var world := {} # model-space rotation away from rest
	var place := {} # model-space position
	for i in skel.get_bone_count():
		var b := skel.get_bone_name(i)
		var parent := skel.get_bone_parent(i)
		var pn := skel.get_bone_name(parent) if parent >= 0 else ""
		var up: Quaternion = world[pn] if parent >= 0 else Quaternion.IDENTITY
		var at: Vector3 = place[pn] + up * (rest_pos[b] - rest_pos[pn]) if parent >= 0 else rest_pos[b]
		var q := up
		if TORSO.has(b):
			q = body_turn(TORSO[b])
			if b == "Hips":
				at += shift
			elif b == "UpperChest":
				q = q * Quaternion(Vector3.RIGHT, breath * .012)
		elif b == "Neck":
			q = up.slerp(turn["Head"], .5)
		elif b.ends_with("Shoulder"):
			var side := b.trim_suffix("Shoulder")
			var s := 1.0 if side == "Left" else -1.0
			q = up * Quaternion(Vector3.BACK, s * (shrug[side] * .42 + breath * .012))
		elif springs.has(b):
			q = _swing(springs[b], at, up, delta)
		elif curl.has(b):
			q = up * Quaternion(axis[b], curl[b][0])
		elif b == "Head" or b.contains("Arm") or b.ends_with("Hand"):
			q = turn[b]
		world[b] = q.normalized()
		place[b] = at
		var parent_rot: Quaternion = up * rest[pn] if parent >= 0 else Quaternion.IDENTITY
		skel.set_bone_pose_rotation(i, (parent_rot.inverse() * world[b] * rest[b]).normalized())
		if b == "Hips":
			skel.set_bone_pose_position(i, parent_rot.inverse() * (at - place[pn]))

## A damped spring at the cloth tip: it trails behind when the body moves, then settles.
func _swing(sp: Dictionary, at: Vector3, up: Quaternion, delta: float) -> Quaternion:
	var aim: Vector3 = up * sp.dir
	# Cloth hangs: part of the way back to its natural direction when the body tilts.
	aim = aim.lerp(sp.dir, sp.hang).normalized()
	var home: Vector3 = at + aim * sp.len
	if sp.tip.distance_to(home) > .5:
		sp.tip = home
		sp.vel = Vector3.ZERO
	var left := minf(delta, .1)
	while left > 0.0:
		var h := minf(left, .01)
		sp.vel += ((home - sp.tip) * sp.stiff - sp.vel * 9.0) * h
		sp.tip += sp.vel * h
		left -= h
	var dir: Vector3 = (sp.tip - at).normalized()
	var off := aim.angle_to(dir)
	if off > sp.limit:
		dir = aim.slerp(dir, sp.limit / off).normalized()
		sp.tip = at + dir * sp.len
	return _arc(up * sp.dir, dir) * up
