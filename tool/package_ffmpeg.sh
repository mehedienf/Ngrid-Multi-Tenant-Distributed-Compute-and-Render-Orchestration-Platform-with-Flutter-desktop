#!/usr/bin/env bash
set -euo pipefail

# Copy prebuilt, self-contained FFmpeg tools into Flutter assets.
# Usage:
#   tool/package_ffmpeg.sh macos arm64 /path/to/ffmpeg-release
# The source directory must contain ffmpeg and ffprobe. Prefer static builds;
# dynamically linked Homebrew binaries are not portable to another computer.

platform="${1:?platform: macos|windows|linux}"
architecture="${2:?architecture: arm64|x64}"
source_dir="${3:?directory containing ffmpeg and ffprobe}"
target="assets/ffmpeg/${platform}-${architecture}"

if [[ "$platform" == "windows" ]]; then
  ffmpeg_name="ffmpeg.exe"
  ffprobe_name="ffprobe.exe"
else
  ffmpeg_name="ffmpeg"
  ffprobe_name="ffprobe"
fi

for executable in "$ffmpeg_name" "$ffprobe_name"; do
  if [[ ! -f "$source_dir/$executable" ]]; then
    echo "Missing $source_dir/$executable" >&2
    exit 1
  fi
done

mkdir -p "$target"
cp "$source_dir/$ffmpeg_name" "$target/$ffmpeg_name"
cp "$source_dir/$ffprobe_name" "$target/$ffprobe_name"

if [[ "$platform" != "windows" ]]; then
  chmod +x "$target/$ffmpeg_name" "$target/$ffprobe_name"
fi

echo "Packaged $platform-$architecture FFmpeg runtime in $target"
