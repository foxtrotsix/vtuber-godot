extends Node3D
## Azila VTuber: starts the webcam tracker, listens on localhost and drives the avatar.
## Options after "--": --camera=N or --camera=/path/video.mp4, --no-tracker, --debug, --port=N

const SKY := Color(.75, .85, .9)
const VIEWS := [[Vector3(0, .27, 0), 4.1], [Vector3(0, .42, 0), 2.3], [Vector3.ZERO, 6.2]] # target, distance
const HELP := "C: kalibrasi (lihat lurus ke kamera)\nV: ganti tampilan   Scroll: zoom\nG: latar hijau untuk OBS\nD: jendela debug kamera\n[ dan ]: kepekaan kedip\n- dan =: gerakan lebih cepat / lebih halus\nR: mulai ulang kamera\nH: sembunyikan teks\nEsc: keluar"

var rig := AvatarRig.new()
var cam := Camera3D.new()
var env := Environment.new()
var label := Label.new()
var udp := PacketPeerUDP.new()
var tracker_pid := -1
var use_tracker := true
var debug := false
var port := 39539
var camera := "0"
var view := 0
var zoom := 1.0
var status := ""
var packet_age := 99.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--camera="):
			camera = a.trim_prefix("--camera=")
		elif a == "--no-tracker":
			use_tracker = false
		elif a.begins_with("--port="):
			port = a.trim_prefix("--port=").to_int()
		elif a == "--debug":
			debug = true
	add_child(rig)
	cam.fov = 20
	add_child(cam)
	env.background_mode = Environment.BG_COLOR
	env.background_color = SKY
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	label.position = Vector2(16, 12)
	label.add_theme_color_override("font_color", Color.BLACK)
	label.add_theme_font_size_override("font_size", 15)
	add_child(label)
	_frame()
	if udp.bind(port, "127.0.0.1", 1 << 20) != OK:
		status = "Port %d sedang dipakai. Apakah program ini sudah terbuka?" % port
	elif use_tracker:
		_start_tracker()

func _start_tracker() -> void:
	_stop_tracker()
	var dir := ProjectSettings.globalize_path("res://tracker/")
	var python := dir + ".venv/bin/python"
	if not FileAccess.file_exists(python):
		status = "Pelacak belum terpasang. Jalankan ./setup.sh"
		return
	status = "Menyalakan kamera..."
	var args: PackedStringArray = [dir + "tracker.py", "--camera", camera,
		"--port", str(port), "--parent", str(OS.get_process_id())]
	if debug:
		args.append("--debug")
	tracker_pid = OS.create_process(python, args)

func _stop_tracker() -> void:
	if tracker_pid > 0 and OS.is_process_running(tracker_pid):
		OS.kill(tracker_pid)
	tracker_pid = -1

func _exit_tree() -> void:
	_stop_tracker()

func _frame() -> void:
	cam.position = VIEWS[view][0] + Vector3(0, 0, VIEWS[view][1] * zoom)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(zoom * .94, .5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(zoom / .94, 2.0)
		_frame()
	if not (event is InputEventKey and event.pressed and not event.is_echo()):
		return
	match event.keycode:
		KEY_C:
			rig.calibrate()
		KEY_V:
			view = (view + 1) % VIEWS.size()
			zoom = 1.0
			_frame()
		KEY_G:
			env.background_color = SKY if env.background_color == Color.GREEN else Color.GREEN
		KEY_H:
			label.visible = not label.visible
		KEY_D:
			debug = not debug
			_start_tracker()
		KEY_BRACKETLEFT:
			rig.blink_sensitivity = minf(rig.blink_sensitivity + .02, .5)
		KEY_BRACKETRIGHT:
			rig.blink_sensitivity = maxf(rig.blink_sensitivity - .02, .06)
		KEY_MINUS:
			rig.smoothing = maxi(rig.smoothing - 1, 0)
		KEY_EQUAL:
			rig.smoothing = mini(rig.smoothing + 1, rig.SMOOTH_RATES.size() - 1)
		KEY_R:
			_start_tracker()
		KEY_ESCAPE:
			get_tree().quit()

func _process(delta: float) -> void:
	packet_age += delta
	var newest := PackedByteArray()
	while udp.get_available_packet_count() > 0:
		newest = udp.get_packet()
	if not newest.is_empty():
		var data: Variant = JSON.parse_string(newest.get_string_from_utf8())
		if data is Dictionary:
			_receive(data)
	if packet_age > 2.0 and tracker_pid > 0 and not OS.is_process_running(tracker_pid) and not status.begins_with("Galat"):
		status = "Galat: pelacak berhenti. Tekan R untuk mencoba lagi."
	label.text = status + "\n\n" + HELP

func _receive(data: Dictionary) -> void:
	packet_age = 0.0
	if data.has("error"):
		status = "Galat: " + data.error
	elif data.has("status"):
		status = data.status
	else:
		rig.apply(data)
		var hands: Dictionary = data.hands
		status = "Kamera %d fps | wajah %s | badan %s | tangan %d\nKedip: kiri %+.2f  kanan %+.2f  (tertutup di atas %.2f)\nKehalusan: %d dari 5" % [data.fps,
			"ok" if data.face else "-", "ok" if data.pose else "-", hands.size(),
			rig.raw_blink[0] - rig.neutral_blink[0], rig.raw_blink[1] - rig.neutral_blink[1], rig.blink_sensitivity, rig.smoothing + 1]
