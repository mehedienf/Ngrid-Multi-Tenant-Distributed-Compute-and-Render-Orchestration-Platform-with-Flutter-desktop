import 'dart:io';

import 'ffmpeg_binary_resolver.dart';

class HardwareProfile {
  const HardwareProfile({
    required this.hostname,
    required this.os,
    required this.cpuCores,
    required this.ipAddress,
    required this.ffmpegAvailable,
    required this.ffprobeAvailable,
  });

  final String hostname;
  final String os;
  final int cpuCores;
  final String ipAddress;
  final bool ffmpegAvailable;
  final bool ffprobeAvailable;

  bool get mediaToolsAvailable => ffmpegAvailable && ffprobeAvailable;
}

class HardwareProfiler {
  HardwareProfiler({FFmpegBinaryResolver? binaries})
    : _binaries = binaries ?? FFmpegBinaryResolver();

  final FFmpegBinaryResolver _binaries;

  Future<HardwareProfile> inspect() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    final addresses = interfaces
        .expand((interface) => interface.addresses)
        .where((address) => !address.isLoopback)
        .map((address) => address.address);
    final ffmpeg = await _isAvailable(_binaries.ffmpeg);
    final ffprobe = await _isAvailable(_binaries.ffprobe);
    return HardwareProfile(
      hostname: Platform.localHostname,
      os: Platform.operatingSystem,
      cpuCores: Platform.numberOfProcessors,
      ipAddress: addresses.firstOrNull ?? '127.0.0.1',
      ffmpegAvailable: ffmpeg,
      ffprobeAvailable: ffprobe,
    );
  }

  Future<bool> _isAvailable(String executable) async {
    try {
      final result = await Process.run(executable, ['-version']);
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  String get installInstructions =>
      'The bundled FFmpeg runtime is missing for this platform. '
      'Install the app package again with its FFmpeg runtime, or use a '
      'development PATH fallback.';
}
