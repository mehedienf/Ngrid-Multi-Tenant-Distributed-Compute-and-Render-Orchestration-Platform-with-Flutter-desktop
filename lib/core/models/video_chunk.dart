enum ChunkStatus { pending, processing, complete, failed }

class VideoChunk {
  const VideoChunk({
    required this.id,
    required this.index,
    required this.path,
    required this.durationSeconds,
    this.status = ChunkStatus.pending,
    this.progress = 0,
    this.workerId,
    this.resultPath,
    this.sha256,
  });

  final String id;
  final int index;
  final String path;
  final double durationSeconds;
  final ChunkStatus status;
  final double progress;
  final String? workerId;
  final String? resultPath;
  final String? sha256;

  VideoChunk copyWith({
    ChunkStatus? status,
    double? progress,
    String? workerId,
    String? resultPath,
    String? sha256,
    bool clearWorker = false,
    bool clearResult = false,
    bool clearSha256 = false,
  }) => VideoChunk(
    id: id,
    index: index,
    path: path,
    durationSeconds: durationSeconds,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    workerId: clearWorker ? null : workerId ?? this.workerId,
    resultPath: clearResult ? null : resultPath ?? this.resultPath,
    sha256: clearSha256 ? null : sha256 ?? this.sha256,
  );
}
