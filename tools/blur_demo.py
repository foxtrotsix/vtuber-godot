"""Makes docs/demo.mp4 and docs/demo.gif from a screen recording, with the camera picture blurred.

Only the drawn arm/finger lines and the text are kept; face dots are dropped.
The numbers below fit the 1920x1080 side-by-side layout of source/demo_original.mp4.
Usage: tracker/.venv/bin/python tools/blur_demo.py source/demo_original.mp4 docs
"""
import subprocess
import sys

import cv2
import numpy as np

src, out = sys.argv[1:3]
START, END = 4.6, 28.0
X0, X1, Y0, Y1 = 52, 986, 198, 902          # camera picture, slightly oversized
TEXT_W, TEXT_H = 560, 160                   # text block in its top-left corner


def hide(frame):
    cam = frame[Y0:Y1, X0:X1]
    h, w = cam.shape[:2]
    # 14 x 10 averaged cells: fine detail is thrown away, not just softened.
    small = cv2.GaussianBlur(cv2.resize(cam, (14, 10), interpolation=cv2.INTER_AREA), (3, 3), 0)
    soft = cv2.resize(small, (w, h), interpolation=cv2.INTER_CUBIC)
    hsv = cv2.cvtColor(cam, cv2.COLOR_BGR2HSV)
    keep = cv2.inRange(hsv, (50, 110, 150), (70, 255, 255))      # green: arm used
    keep |= cv2.inRange(hsv, (22, 140, 185), (32, 255, 255))     # yellow: fingers
    keep |= cv2.inRange(hsv, (0, 150, 200), (6, 255, 255)) | cv2.inRange(hsv, (174, 150, 200), (180, 255, 255))  # red
    count, label, stats, _ = cv2.connectedComponentsWithStats(cv2.dilate(keep, np.ones((3, 3), np.uint8)))
    big = np.isin(label, [i for i in range(1, count) if stats[i, cv2.CC_STAT_AREA] > 60])
    keep = np.where(big, keep, 0).astype(np.uint8)
    block = cam[:TEXT_H, :TEXT_W]
    # Rows 1-2 are coloured, rows 3-4 white with a known width, so the grey wall cannot slip through.
    text = np.zeros(block.shape[:2], np.uint8)
    text[:84] = np.where((hsv[:84, :TEXT_W, 1] > 95) & (hsv[:84, :TEXT_W, 2] > 95), 255, 0)
    for y0, y1, width in ((84, 122, 392), (122, TEXT_H, 288)):
        text[y0:y1, :width] = np.where(block[y0:y1, :width].min(2) > 110, 255, 0)
    soft[:TEXT_H, :TEXT_W] = (soft[:TEXT_H, :TEXT_W] * .35).astype(np.uint8)
    keep[:TEXT_H, :TEXT_W] = text
    a = cv2.GaussianBlur(keep, (3, 3), 0)[..., None] / 255.0
    frame[Y0:Y1, X0:X1] = (cam * a + soft * (1 - a)).astype(np.uint8)
    return frame


cap = cv2.VideoCapture(src)
fps = cap.get(cv2.CAP_PROP_FPS)
enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", "1920x1080", "-r", str(fps / 2), "-i", "-",
                        "-vf", "crop=1850:1060:60:10,scale=1280:-2", "-an", "-c:v", "libx264", "-crf", "24", "-pix_fmt", "yuv420p",
                        "-movflags", "+faststart", f"{out}/demo.mp4"], stdin=subprocess.PIPE)
n = 0
while cap.grab():
    t = n / fps
    if START <= t < END and n % 2 == 0:
        enc.stdin.write(hide(cap.retrieve()[1]).tobytes())
    n += 1
    if t >= END:
        break
enc.stdin.close()
if enc.wait():
    sys.exit("ffmpeg gagal")
subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", "2.9", "-t", "10", "-i", f"{out}/demo.mp4", "-vf",
                "fps=12,scale=720:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];"
                "[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle", f"{out}/demo.gif"], check=True)
