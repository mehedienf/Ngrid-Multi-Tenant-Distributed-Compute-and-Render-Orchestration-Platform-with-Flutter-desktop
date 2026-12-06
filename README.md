# ngrid

ngrid is a Flutter desktop MVP for distributing FFmpeg video encoding across
computers on the same local network. The Master Studio splits a video into
keyframe-aligned segments, assigns segments to connected workers, verifies
returned files with SHA-256, and concatenates the result.

## Requirements

- Flutter 3.38+ and Dart 3.14+
- A platform-specific FFmpeg runtime bundled under `assets/ffmpeg/` on every participating computer
- macOS, Windows, or Linux desktop build support enabled in Flutter
- Master and workers on a LAN that permits UDP broadcast and peer-to-peer HTTP
  and WebSocket traffic

The project bundles FFmpeg builds from the `eugeneware/ffmpeg-static` release
`b6.1.1` in `assets/ffmpeg/` for macOS arm64/x64, Linux arm64/x64, and Windows
x64. The binaries include
`ffmpeg`, `ffprobe`, H.264 (`libx264`), and H.265 (`libx265`). The corresponding
upstream license and build README are included beside each binary. Development
can still fall back to FFmpeg in `PATH` if the platform bundle is absent.

These binaries are GPL builds (and the macOS arm64 upstream build reports
`--enable-nonfree`). Check the included per-platform `LICENSE.txt` and `README.txt`
and obtain legal review before redistributing this application. Static binaries
are large; all bundled platform pairs currently occupy roughly 645 MB. Windows
ARM64 is not provided by the selected upstream build.

## Run

```sh
flutter pub get
flutter run -d macos
```

Replace `macos` with `windows` or `linux` on the corresponding development
host. To create a desktop release, run `flutter build macos`,
`flutter build windows`, or `flutter build linux`.

On the Master, choose a supported video, set the encoding preset, and start a
render. Share the displayed LAN address, port, and access key with each Worker.
In Worker Node mode, enter those values, connect to the Master, and enable the
worker. The Master uses its own CPU by default; disable **Use this PC** to
reserve the Master for orchestration.

## Architecture

- `lib/core/`: transport-neutral node/job/chunk/preset models, FFmpeg execution,
  and host profiling.
- `lib/features/discovery/`: `NodeDiscoveryService` and UDP LAN discovery with
  two-second heartbeats and offline expiry.
- `lib/features/master_render/`: video preparation, job scheduler, result
  verification/merge, the `ComputeTransportService` contract, and the LAN
  HTTP/WebSocket server.
- `lib/features/worker_node/`: worker connection, chunk download/encoding/
  upload, task progress, worker controls, and a replaceable worker transport
  contract.
- `lib/shared/`: app shell, theme, and common studio components.

The discovery and compute-transport interfaces isolate the domain/controller
from the current LAN implementation so a cloud transport can be added later.
The LAN MVP currently uses unauthenticated UDP heartbeats and a per-render
random access key for HTTP/WebSocket transfer; use it only on a trusted LAN.

The scheduler prefers available workers with more CPU cores, retries failed or
disconnected assignments up to three times, and can render one chunk locally
alongside remote workers. Chunks are split on source keyframes; exact segment
lengths therefore depend on the input video's keyframe spacing.



assets/ffmpeg/
├── macos-arm64/
│   ├── ffmpeg
│   └── ffprobe
├── macos-x64/
│   ├── ffmpeg
│   └── ffprobe
├── windows-x64/
│   ├── ffmpeg.exe
│   └── ffprobe.exe
└── linux-x64/
    ├── ffmpeg
    └── ffprobe
