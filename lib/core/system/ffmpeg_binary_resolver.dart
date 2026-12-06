import 'dart:io';

import 'package:path/path.dart' as p;

/// Resolves FFmpeg from the application bundle first.
///
/// The system PATH fallback is intentionally retained for development and for
/// builds that do not yet include a native binary for the current platform.
class FFmpegBinaryResolver {
  String get ffmpeg => _resolve('ffmpeg');
  String get ffprobe => _resolve('ffprobe');

  String _resolve(String executable) {
    final bundled = _bundledPath(executable);
    if (File(bundled).existsSync()) return bundled;
    return executable;
  }

  String _bundledPath(String executable) {
    final platform = switch (Platform.operatingSystem) {
      'macos' => 'macos-$_architecture',
      'windows' => 'windows-$_architecture',
      'linux' => 'linux-$_architecture',
      _ => '${Platform.operatingSystem}-$_architecture',
    };
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final assetsDirectory = Platform.isMacOS
        ? p.join(
            executableDirectory,
            '..',
            'Frameworks',
            'App.framework',
            'Resources',
            'flutter_assets',
          )
        : p.join(executableDirectory, 'data', 'flutter_assets');
    final filename = Platform.isWindows ? '$executable.exe' : executable;
    return p.join(assetsDirectory, 'assets', 'ffmpeg', platform, filename);
  }

  String get _architecture {
    final runtime = Platform.version.toLowerCase();
    if (runtime.contains('arm64') || runtime.contains('aarch64')) {
      return 'arm64';
    }
    if (runtime.contains('x64') || runtime.contains('x86_64')) return 'x64';
    return 'x64';
  }
}
