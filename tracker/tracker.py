"""Webcam -> MediaPipe face / hands / pose -> JSON over UDP to Godot (localhost only).

No frames are stored or sent anywhere; only landmark numbers leave this process.
"""
import argparse, json, os, shutil, signal, socket, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np
from mediapipe.tasks.python import BaseOptions, vision

MODELS = Path(__file__).resolve().parent / "models"
POSE_POINTS = (0, 7, 8, 11, 12, 13, 14, 15, 16)  # nose, ears, shoulders, elbows, wrists (left, right)
WINDOW = "Azila - debug kamera"
MODE = vision.RunningMode.VIDEO


def base(name):
    return BaseOptions(model_asset_path=str(MODELS / name))


HAND_LINES = [(0, 1), (1, 2), (2, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (5, 9), (9, 10), (10, 11), (11, 12),
              (9, 13), (13, 14), (14, 15), (15, 16), (13, 17), (17, 18), (18, 19), (19, 20), (0, 17)]


class OneEuro:
    """Smooths hard while a point is still, lightly while it moves fast."""

    def __init__(self, min_cutoff, beta, still):
        self.min_cutoff, self.beta, self.still = min_cutoff, beta, still  # still: noise speed, m/s
        self.x = self.dx = self.t = None

    def __call__(self, x, t):
        x = np.asarray(x, float)
        if self.x is None or t - self.t > .5:
            self.x, self.dx, self.t = x, np.zeros_like(x), t
            return x
        dt = max(t - self.t, 1e-3)
        alpha = lambda cutoff: 1 / (1 + 1 / (2 * np.pi * cutoff * dt))
        self.dx = self.dx + alpha(2.0) * ((x - self.x) / dt - self.dx)
        speed = np.linalg.norm(self.dx, axis=-1, keepdims=True)
        self.x = self.x + alpha(self.min_cutoff + self.beta * np.maximum(speed - self.still, 0)) * (x - self.x)
        self.t = t
        return self.x


class Gate:
    """Turns on after `on` good frames in a row, off after `off` bad ones."""

    def __init__(self, on=2, off=6):
        self.on, self.off, self.count, self.open = on, off, 0, False

    def __call__(self, good):
        self.count = self.count + 1 if good != self.open else 0
        if self.count >= (self.off if self.open else self.on):
            self.open, self.count = not self.open, 0
        return self.open


class Tracker:
    def __init__(self, hands=True):
        self.face = vision.FaceLandmarker.create_from_options(vision.FaceLandmarkerOptions(
            base_options=base("face_landmarker.task"), running_mode=MODE, num_faces=1,
            output_face_blendshapes=True, output_facial_transformation_matrixes=True))
        self.hand = self.pose = None
        if hands:
            self.hand = vision.HandLandmarker.create_from_options(vision.HandLandmarkerOptions(
                base_options=base("hand_landmarker.task"), running_mode=MODE, num_hands=2,
                min_hand_detection_confidence=.6, min_hand_presence_confidence=.6, min_tracking_confidence=.6))
            self.pose = vision.PoseLandmarker.create_from_options(vision.PoseLandmarkerOptions(
                base_options=base("pose_landmarker_full.task"), running_mode=MODE))
        self.pool = ThreadPoolExecutor(3)
        self.debug = {}
        self.pose_filter = OneEuro(.7, 10.0, .15)
        self.turn_filter = OneEuro(1.0, 6.0, .10)     # head rotation matrix rows
        self.place_filter = OneEuro(.8, .25, 2.0)     # head position, cm
        self.shape_filter = OneEuro(2.0, 6.0, .30)    # expression values, except blinks
        self.hand_filter = {side: OneEuro(.7, 18.0, .10) for side in ("left", "right")}
        self.hand_gate = {side: Gate() for side in ("left", "right")}
        self.arm_gate = {side: Gate() for side in ("left", "right")}

    def process(self, bgr, ms):
        image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB))
        jobs = [self.pool.submit(t.detect_for_video, image, ms) if t else None
                for t in (self.face, self.hand, self.pose)]
        face, hand, pose = (j.result() if j else None for j in jobs)
        t = ms / 1000
        out = {"face": None, "pose": None, "hands": {}}
        if face.face_blendshapes and face.facial_transformation_matrixes:
            m = np.asarray(face.facial_transformation_matrixes[0], float)
            turn, place = self.turn_filter(m[:3, :3], t), self.place_filter(m[None, :3, 3], t)[0]
            names = [c.category_name for c in face.face_blendshapes[0]]
            raw = np.array([[c.score] for c in face.face_blendshapes[0]])
            smooth = self.shape_filter(raw, t)
            out["face"] = {
                "m": [round(float(v), 5) for r in range(3) for v in (*turn[r], place[r])],  # row-major 3x4
                # Blinks stay raw: they are short, and Godot turns them into open/closed itself.
                "b": {n: round(float((raw if n.startswith("eyeBlink") else smooth)[i, 0]), 4) for i, n in enumerate(names)}}
        wrists = {}
        arms = {"left": (False, "badan tidak terlihat"), "right": (False, "badan tidak terlihat")}
        self.debug = {"image": None, "arms": arms, "hands": {}, "face": face, "rejected": []}
        found = {}
        if pose and pose.pose_world_landmarks:
            world, img = pose.pose_world_landmarks[0], pose.pose_landmarks[0]
            wrists = {"left": img[15], "right": img[16]}
            self.debug["image"] = img
        if hand:
            found = self.assign_hands(hand, wrists, image.width / image.height)
        if wrists:
            pts = self.pose_filter([(world[i].x, world[i].y, world[i].z) for i in POSE_POINTS], t)
            out["pose"] = {str(i): [round(float(v), 4) for v in p] + [round(img[i].visibility, 3)]
                           for i, p in zip(POSE_POINTS, pts)}
            for k, side in enumerate(("left", "right")):
                arms[side] = self.check_arm(img, k, side in found, self.arm_gate[side].open)
        for side in ("left", "right"):
            if side in found:
                index, world_pts = found[side]
                smooth = self.hand_filter[side](world_pts, t)
                self.debug["hands"][side] = hand.hand_landmarks[index]
                if self.hand_gate[side](True):
                    out["hands"][side] = [[round(float(v), 4) for v in p] for p in smooth]
            else:
                self.hand_gate[side](False)
        # Godot only moves an arm when it is really in the picture.
        out["arms"] = {side: self.arm_gate[side](arms[side][0]) for side in arms}
        return out

    @staticmethod
    def check_arm(img, k, has_hand, active):
        """MediaPipe also guesses joints outside the picture; those guesses wander, so refuse them."""
        shoulder, elbow, wrist = img[11 + k], img[13 + k], img[15 + k]
        inside = lambda p, m: m < p.x < 1 - m and m < p.y < 1 - m
        if shoulder.visibility < .5:
            return False, "bahu tidak terlihat"
        if not inside(wrist, .0 if has_hand else .03):
            return False, "tangan di luar gambar"
        if has_hand:
            return True, "ok"
        # Fast motion blurs the wrist, so an arm already in use is kept on weaker evidence.
        if wrist.visibility < (.5 if active else .8) or elbow.visibility < (.4 if active else .6) or not inside(elbow, 0):
            return False, "kurang yakin"
        return True, "ok (tanpa jari)"

    def assign_hands(self, hand, wrists, aspect):
        """Side comes from the nearest pose wrist; the classifier's label is only a fallback."""
        found = []
        for i, lm in enumerate(hand.hand_landmarks):
            pts = [(p.x, p.y, p.z) for p in hand.hand_world_landmarks[i]]
            size = ((lm[9].x - lm[0].x) * aspect) ** 2 + (lm[9].y - lm[0].y) ** 2
            label = hand.handedness[i][0].category_name.lower()
            near = False
            for side in ("left", "right"):
                if wrists:
                    w = wrists[side]
                    cost = ((w.x - lm[0].x) * aspect) ** 2 + (w.y - lm[0].y) ** 2
                    if cost > max(size * 2.5, .01):
                        continue  # not attached to this arm
                else:
                    cost = 0.0 if side == label else 1.0
                near = True
                found.append((cost, i, side, pts))
            if not near:
                self.debug["rejected"].append(lm)
        result, used = {}, set()
        for _, i, side, pts in sorted(found, key=lambda f: f[0]):
            if i not in used and side not in result:
                result[side] = (i, pts)
                used.add(i)
        return result


def draw_debug(frame, tracker, out):
    """Mirrored camera picture with what was detected. Green is used, red is refused."""
    h, w = frame.shape[:2]
    view = cv2.flip(frame, 1)
    at = lambda p: (int((1 - p.x) * w), int(p.y * h))
    green, red, yellow = (80, 220, 80), (60, 60, 240), (60, 220, 240)
    d = tracker.debug
    if d["face"].face_landmarks:
        for p in d["face"].face_landmarks[0][::4]:
            cv2.circle(view, at(p), 1, (220, 200, 120), -1)
    notes = []
    for k, side in enumerate(("left", "right")):
        used = out["arms"][side]
        if d["image"]:
            joints = [at(d["image"][i + k]) for i in (11, 13, 15)]
            for a, b in zip(joints, joints[1:]):
                cv2.line(view, a, b, green if used else red, 3)
        name = "Kiri" if side == "left" else "Kanan"
        notes.append((f"Lengan {name}: {'DIPAKAI' if used else 'diabaikan'} - {d['arms'][side][1]}", green if used else red))
        if side in d["hands"]:
            lm = d["hands"][side]
            for a, b in HAND_LINES:
                cv2.line(view, at(lm[a]), at(lm[b]), yellow if side in out["hands"] else red, 2)
            cv2.putText(view, name, at(lm[0]), cv2.FONT_HERSHEY_SIMPLEX, .7, yellow, 2)
    for lm in d["rejected"]:
        for a, b in HAND_LINES:
            cv2.line(view, at(lm[a]), at(lm[b]), red, 1)
    notes.append((f"{out['fps']} fps, {out['ms']} ms, kecerahan {int(frame.mean())}/255", (255, 255, 255)))
    if out["face"]:
        b = out["face"]["b"]
        notes.append((f"Kedip kiri {b['eyeBlinkLeft']:.2f}  kanan {b['eyeBlinkRight']:.2f}", (255, 255, 255)))
    for i, (text, color) in enumerate(notes):
        (tw, th), _ = cv2.getTextSize(text, cv2.FONT_HERSHEY_SIMPLEX, .5, 1)
        y = 24 + i * 24
        cv2.rectangle(view, (4, y - th - 5), (14 + tw, y + 6), (30, 30, 30), -1)
        cv2.putText(view, text, (9, y), cv2.FONT_HERSHEY_SIMPLEX, .5, color, 1, cv2.LINE_AA)
    return view


class Camera:
    """Keeps only the newest frame so slow inference never builds up delay."""

    def __init__(self, source):
        self.live = str(source).isdigit()
        self.cap = cv2.VideoCapture(int(source), cv2.CAP_V4L2) if self.live else cv2.VideoCapture(source)
        if self.live:
            self.cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
            self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
            self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
            self.cap.set(cv2.CAP_PROP_FPS, 30)
            if shutil.which("v4l2-ctl"):  # otherwise the webcam halves its frame rate in dim rooms
                subprocess.run(["v4l2-ctl", "-d", f"/dev/video{source}", "-c", "exposure_dynamic_framerate=0"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        self.ok = self.cap.isOpened()
        self.frame, self.seq, self.cond = None, 0, threading.Condition()
        if self.live and self.ok:
            threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self):
        while True:
            ok, frame = self.cap.read()
            with self.cond:
                self.ok = ok
                self.frame, self.seq = frame, self.seq + 1
                self.cond.notify()
            if not ok:
                return

    def read(self, last):
        if not self.live:
            ok, frame = self.cap.read()
            return (frame if ok else None), last + 1
        with self.cond:
            self.cond.wait_for(lambda: self.seq != last, timeout=5)
            return (self.frame if self.ok and self.seq != last else None), self.seq


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--camera", default="0", help="camera number or a video file")
    ap.add_argument("--port", type=int, default=39539)
    ap.add_argument("--parent", type=int, default=0, help="exit when this process is gone")
    ap.add_argument("--no-hands", action="store_true")
    ap.add_argument("--debug", action="store_true", help="show the camera with detected points")
    ap.add_argument("--seconds", type=float, default=0, help="stop after this long (testing)")
    a = ap.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    def send(data):
        try:
            sock.sendto(json.dumps(data, separators=(",", ":")).encode(), ("127.0.0.1", a.port))
        except OSError:
            pass

    send({"status": "Memuat MediaPipe..."})
    tracker = Tracker(not a.no_hands)
    cam = Camera(a.camera)
    if not cam.ok:
        send({"error": f"Kamera {a.camera} tidak bisa dibuka. Tutup aplikasi lain yang memakainya."})
        sys.exit(1)
    debug = a.debug
    if debug:
        cv2.namedWindow(WINDOW, cv2.WINDOW_NORMAL)
        cv2.resizeWindow(WINDOW, 800, 600)
    start = tick = time.monotonic()
    seq, n, fps, last_ms = 0, 0, 0.0, -1
    while True:
        if a.parent and not os.path.exists(f"/proc/{a.parent}"):
            os._exit(0)
        frame, seq = cam.read(seq)
        if frame is None:
            if cam.live:
                send({"error": "Kamera berhenti mengirim gambar."})
                os._exit(1)
            break
        now = time.monotonic()
        last_ms = max(last_ms + 1, int((now - start) * 1000))
        out = tracker.process(frame, last_ms)
        n += 1
        if now - tick >= 1:
            fps, n, tick = n / (now - tick), 0, now
        out["fps"] = round(fps, 1)
        out["ms"] = round((time.monotonic() - now) * 1000, 1)
        send(out)
        if debug:
            cv2.imshow(WINDOW, draw_debug(frame, tracker, out))
            cv2.waitKey(1)
            if cv2.getWindowProperty(WINDOW, cv2.WND_PROP_VISIBLE) < 1:
                debug = False
                cv2.destroyAllWindows()
        if a.seconds and now - start > a.seconds:
            break
    print(f"last fps {fps:.1f}")
    os._exit(0)


if __name__ == "__main__":
    main()
