# Bundled FFmpeg binaries

Source: `eugeneware/ffmpeg-static` release `b6.1.1`.
Download page: https://github.com/eugeneware/ffmpeg-static/releases/tag/b6.1.1

Included platform pairs:

- `macos-arm64`: `ffmpeg-darwin-arm64`, `ffprobe-darwin-arm64`
- `macos-x64`: `ffmpeg-darwin-x64`, `ffprobe-darwin-x64`
- `linux-arm64`: `ffmpeg-linux-arm64`, `ffprobe-linux-arm64`
- `linux-x64`: `ffmpeg-linux-x64`, `ffprobe-linux-x64`
- `windows-x64`: `ffmpeg-win32-x64`, `ffprobe-win32-x64`

Each platform directory includes the upstream `LICENSE.txt` and `README.txt`.
Binaries include the H.264 (`libx264`) and H.265 (`libx265`) encoders used by
ngrid. The upstream macOS arm64 build enables nonfree components. Review the
per-platform notices and licensing obligations before distributing builds.

The Linux binaries are statically linked. macOS/Windows binaries are native
executables supplied by the upstream project. The upstream release does not
provide a Windows ARM64 executable.
