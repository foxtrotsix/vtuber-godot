<div align="center">

# Azila VTuber

**Avatar VTuber 3D yang mengikuti gerakan Anda lewat webcam laptop.**
Dibuat dengan Godot dan MediaPipe, tanpa alat pelacak khusus.

![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478CBF?logo=godotengine&logoColor=white)
![Python 3.12](https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white)
![MediaPipe 1.5](https://img.shields.io/badge/MediaPipe-1.5-0097A7)
![Linux](https://img.shields.io/badge/Platform-Linux-FCC624?logo=linux&logoColor=black)

![Demo Azila mengikuti gerakan pengguna](docs/demo.gif)

[Tonton video demo lengkap (MP4)](docs/demo.mp4)

<sub>Gambar kamera di demo sengaja diburamkan. Garisnya adalah hasil pelacakan asli.</sub>

</div>

## Daftar isi

- [Fitur](#fitur)
- [Kebutuhan](#kebutuhan)
- [Mulai cepat](#mulai-cepat)
- [Kontrol](#kontrol)
- [Siaran dengan OBS](#siaran-dengan-obs)
- [Jendela debug](#jendela-debug)
- [Mengatasi masalah](#mengatasi-masalah)
- [Cara kerja](#cara-kerja)
- [Pengembangan](#pengembangan)
- [Batasan](#batasan)
- [Privasi](#privasi)
- [Kredit dan lisensi](#kredit-dan-lisensi)

## Fitur

- **Wajah:** arah kepala, lirikan, senyum, bentuk mulut, dan kedip terpisah untuk tiap mata.
- **Tangan:** lengan, pergelangan, dan tekukan setiap jari.
- **Badan:** condong, berputar, bergeser, dan mengangkat bahu.
- **Kain:** rok dan ujung kerudung berayun mengikuti gerakan.
- **Gerakan halus:** getaran kamera diredam, dengan lima tingkat kehalusan.
- **Siap siaran:** latar hijau untuk chroma key di OBS.

| Ekspresi | Jari |
|:---:|:---:|
| ![Contoh ekspresi wajah](docs/wajah_ekspresi.jpg) | ![Contoh bentuk jari](docs/jari.jpg) |

<details>
<summary>Contoh pose badan</summary>

![Contoh pose badan](docs/pose_badan.jpg)

</details>

## Kebutuhan

| Kebutuhan | Keterangan |
|---|---|
| Linux | Kamera dibaca lewat V4L2 |
| [Godot 4.7](https://godotengine.org/download) | Perintah `godot` harus tersedia di terminal |
| [uv](https://docs.astral.sh/uv/) | Memasang Python 3.12 dan MediaPipe khusus untuk proyek ini |
| `curl` | Mengunduh model MediaPipe |
| Webcam | 640×480 pada 30 fps sudah cukup |
| `v4l2-ctl` (opsional) | Menjaga webcam tetap 30 fps di ruangan redup. Biasanya ada di paket `v4l-utils` |

Sediakan sekitar 1 GB ruang kosong. Internet hanya dibutuhkan saat pemasangan.

## Mulai cepat

Dari folder proyek ini:

```bash
./setup.sh    # sekali saja: memasang MediaPipe dan modelnya di dalam folder ini
./azila.sh    # menjalankan Azila beserta jendela debug kamera
```

Lalu:

1. Duduk tegak sampai **kepala, bahu, dan tangan** terlihat di jendela debug.
2. Lihat lurus ke kamera sekitar 2 detik. Posisi netral dikalibrasi otomatis.
3. Mulai bergerak. Kalau posisi netralnya kurang pas, tekan `C`.

> [!TIP]
> Cahaya dari depan paling berpengaruh pada akurasi jari. Lampu meja yang diarahkan ke wajah sudah sangat membantu.

### Pilihan saat menjalankan

| Perintah | Fungsi |
|---|---|
| `./azila.sh` | Dengan jendela debug |
| `./azila.sh --no-debug` | Tanpa jendela debug, untuk siaran |
| `./azila.sh --camera=1` | Memakai kamera lain |
| `./azila.sh --camera=/path/video.mp4` | Memakai file video sebagai pengganti kamera |
| `./azila.sh --port=39600` | Mengganti port lokal (bawaan 39539) |

## Kontrol

| Tombol | Fungsi |
|:---:|---|
| `C` | Kalibrasi posisi netral |
| `V` | Ganti tampilan: setengah badan, wajah, seluruh badan |
| Scroll | Zoom |
| `G` | Latar hijau |
| `H` | Tampilkan atau sembunyikan teks |
| `D` | Nyalakan atau matikan jendela debug |
| `[` / `]` | Kedip kurang peka / lebih peka |
| `-` / `=` | Gerakan lebih cepat / lebih halus |
| `R` | Mulai ulang kamera |
| `Esc` | Keluar |

### Tingkat kehalusan

Makin halus gerakannya, makin besar jedanya. Angka berikut perkiraan dari simulasi gerakan lengan.

| Tingkat | Jeda | Cocok untuk |
|:---:|:---:|---|
| 1 | 103 ms | Gerakan cepat |
| 2 | 120 ms | |
| 3 | 137 ms | Bawaan |
| 4 | 187 ms | |
| 5 | 237 ms | Mengobrol santai |

## Siaran dengan OBS

1. Jalankan `./azila.sh --no-debug`.
2. Tekan `G` untuk latar hijau, lalu `H` untuk menyembunyikan teks.
3. Di OBS, tambahkan sumber **Window Capture**. Di Wayland, pilih yang bertanda **PipeWire**.
4. Klik kanan sumber itu, pilih **Filters**, lalu tambahkan **Chroma Key** berwarna hijau.
5. Tambahkan mikrofon dan sumber lain seperti biasa.

> [!NOTE]
> Jangan tambahkan webcam yang sama di OBS. Umumnya webcam hanya bisa dipakai satu aplikasi.

## Jendela debug

| Tampilan | Arti |
|---|---|
| Garis hijau | Lengan terbaca dan dipakai |
| Garis merah | Lengan atau tangan diabaikan. Alasan untuk lengan ada di kiri atas |
| Garis kuning | Jari terdeteksi |
| `kecerahan` | Terang gambar dari 0 sampai 255 |

MediaPipe tetap menebak posisi tangan yang berada di luar gambar. Tebakan itu sengaja diabaikan, dan lengan Azila turun ke pose santai.

## Mengatasi masalah

| Masalah | Yang bisa dicoba |
|---|---|
| Kamera tidak bisa dibuka | Tutup aplikasi lain yang memakai webcam, lalu tekan `R`. Kalau ada beberapa kamera, coba `--camera=1` |
| "Port sedang dipakai" | Azila sudah terbuka di jendela lain. Tutup dulu, atau pakai `--port=` |
| "Pelacak belum terpasang" | Jalankan `./setup.sh` |
| Lengan tidak bergerak | Lihat alasannya di jendela debug, lalu mundur sampai tangan masuk gambar |
| Jari tidak akurat | Tambah cahaya dari depan dan hadapkan telapak ke kamera |
| Kedip terlewat | Tekan `]` beberapa kali, atau `C` sambil membuka mata normal |
| Mata sering menutup sendiri | Tekan `[` beberapa kali |
| Avatar miring padahal Anda tegak | Tekan `C` |
| Gerakan tersentak | Tekan `=` |
| Gerakan tertinggal | Tekan `-` |
| Webcam lebih gelap di aplikasi lain | Lihat catatan di bawah |

Agar tetap 30 fps, Azila mematikan mode kamera yang melambat saat ruangan gelap. Setelan ini bisa bertahan setelah program ditutup. Untuk menyalakannya lagi:

```bash
v4l2-ctl -d /dev/video0 -c exposure_dynamic_framerate=1
```

## Cara kerja

```mermaid
flowchart LR
    A[Webcam] --> B[MediaPipe<br/>wajah, tangan, pose]
    B --> C[Pemeriksaan<br/>dan filter getaran]
    C -->|JSON lewat UDP lokal| D[Godot<br/>rig avatar]
    D --> E[Jendela Azila]
    E -.-> F[OBS]
```

1. **Pelacak** (`tracker/tracker.py`) menjalankan tiga model MediaPipe secara paralel, menolak data yang meragukan, lalu meredam getaran dengan filter One Euro.
2. **Rig** (`avatar/avatar_rig.gd`) mengubah titik tubuh menjadi putaran tulang seperti cermin, dan menjaga tangan agar tidak menembus badan.
3. **Wajah** (`avatar/avatar_face.gd`) menggerakkan mata dan mulut lewat shader, bukan dengan menarik mesh.

Godot menyalakan dan menghentikan pelacak secara otomatis.

## Pengembangan

```text
.
├── azila.sh            Menjalankan program
├── setup.sh            Memasang pelacak
├── main.gd, main.tscn  Jendela utama, kontrol, dan penerima data
├── avatar/             Model siap pakai, rig, dan shader wajah
├── tracker/            Pelacak kamera
├── tests/              Uji visual ekspresi, pose, dan jari
├── tools/              Skrip pembuat model dari file sumber
├── source/             Model asli dan bahan mentah
└── docs/               Video dan gambar README
```

### Uji visual

Uji berikut menyimpan gambar ke folder tujuan tanpa memakai kamera:

```bash
mkdir -p /tmp/azila-test
godot --path . -s tests/pose_sheet.gd -- /tmp/azila-test     # pose badan dan lengan
godot --path . -s tests/finger_sheet.gd -- /tmp/azila-test   # bentuk jari
godot --path . -s tests/face_sheet.gd -- /tmp/azila-test     # ekspresi wajah
```

### Membangun ulang model

Hanya perlu setelah mengubah `tools/`. Butuh Blender 5.2.

```bash
./tools/build_model.sh
```

Skrip ini memisahkan mata dan mulut dari tekstur, memasang tulang, lalu meringankan mesh dari sekitar 613 ribu menjadi 184 ribu segitiga. Posisi wajah dan tulang ditulis khusus untuk `source/azila.glb`, jadi model lain perlu penyesuaian di skrip.

### Setelan yang sering diubah

| Setelan | Lokasi |
|---|---|
| Kecepatan animasi kedip | `CLOSE_TIME`, `OPEN_TIME` di `avatar/avatar_rig.gd` |
| Tingkat kehalusan bawaan | `smoothing` di `avatar/avatar_rig.gd` |
| Kekuatan tekukan jari | `BEND_FULL` di `avatar/avatar_rig.gd` |
| Filter getaran | `OneEuro(...)` di `tracker/tracker.py` |

## Batasan

- Kaki tidak dilacak.
- Alis belum bisa bergerak.
- Lengan Azila pendek, jadi tangannya tidak bisa benar-benar menyentuh wajah atau bertepuk.
- Kerudung menyatu dengan baju di model asli, sehingga bisa sedikit tertarik pada gerakan besar.
- Satu kamera kurang akurat membaca jarak maju dan mundur, terutama saat jari saling menutupi.

## Privasi

Gambar kamera diproses di komputer Anda. Azila tidak menyimpan atau mengirimkannya ke internet. Hanya angka posisi tubuh yang dikirim ke Godot, melalui alamat lokal `127.0.0.1`.

## Kredit dan lisensi

- [Godot Engine](https://godotengine.org), lisensi MIT
- [MediaPipe](https://github.com/google-ai-edge/mediapipe), lisensi Apache 2.0
- [One Euro Filter](https://gery.casiez.net/1euro/), oleh Casiez, Roussel, dan Vogel

Lisensi untuk kode dan model Azila **belum ditentukan**. Sebelum ada berkas `LICENSE`, jangan anggap keduanya bebas dipakai ulang.
