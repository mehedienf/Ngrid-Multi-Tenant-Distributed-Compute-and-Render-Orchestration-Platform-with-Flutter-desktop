import 'video_chunk.dart';

enum RenderJobStatus { preparing, rendering, merging, complete, failed }

class RenderJob {
  const RenderJob({
    required this.id,
    required this.inputPath,
    required this.outputPath,
    required this.durationSeconds,
    required this.width,
    required this.height,
    required this.codec,
    required this.frameRate,
    required this.chunks,
    required this.status,
    required this.startedAt,
    this.error,
  });

  final String id;
  final String inputPath;
  final String outputPath;
  final double durationSeconds;
  final int width;
  final int height;
  final String codec;
  final double frameRate;
  final List<VideoChunk> chunks;
  final RenderJobStatus status;
  final DateTime startedAt;
  final String? error;

  double get progress => chunks.isEmpty
      ? 0
      : chunks.fold<double>(0, (total, chunk) => total + chunk.progress) /
            chunks.length;

  RenderJob copyWith({
    List<VideoChunk>? chunks,
    RenderJobStatus? status,
    String? error,
    bool clearError = false,
  }) => RenderJob(
    id: id,
    inputPath: inputPath,
    outputPath: outputPath,
    durationSeconds: durationSeconds,
    width: width,
    height: height,
    codec: codec,
    frameRate: frameRate,
    chunks: chunks ?? this.chunks,
    status: status ?? this.status,
    startedAt: startedAt,
    error: clearError ? null : error ?? this.error,
  );
}
