import 'package:flutter_test/flutter_test.dart';
import 'package:ngrid/core/models/compute_node.dart';
import 'package:ngrid/core/models/render_job.dart';
import 'package:ngrid/core/models/render_preset.dart';
import 'package:ngrid/core/models/video_chunk.dart';

void main() {
  test('worker preset round-trips its wire representation', () {
    const preset = RenderPreset(
      resolution: OutputResolution.p720,
      codec: OutputCodec.h265,
      crf: 26,
      threadLimit: 3,
    );

    final decoded = RenderPreset.fromJson(preset.toJson());

    expect(decoded.resolution, OutputResolution.p720);
    expect(decoded.codec, OutputCodec.h265);
    expect(decoded.crf, 26);
    expect(decoded.threadLimit, 3);
  });

  test('heartbeat JSON restores worker status and identity', () {
    final node = ComputeNode.fromJson({
      'nodeId': 'node-1',
      'hostname': 'render-box',
      'os': 'linux',
      'cpuCores': 8,
      'ipAddress': '192.168.1.20',
      'httpPort': 45455,
      'status': 'BUSY',
      'currentChunkId': 'chunk_001',
    });

    expect(node.nodeId, 'node-1');
    expect(node.status, NodeStatus.busy);
    expect(node.currentChunkId, 'chunk_001');
  });

  test('chunk copyWith can clear worker result metadata for retries', () {
    const chunk = VideoChunk(
      id: 'chunk_001',
      index: 0,
      path: '/tmp/chunk.mp4',
      durationSeconds: 8,
      status: ChunkStatus.complete,
      progress: 1,
      workerId: 'worker-1',
      resultPath: '/tmp/result.mp4',
      sha256: 'digest',
    );

    final retry = chunk.copyWith(
      status: ChunkStatus.pending,
      progress: 0,
      clearWorker: true,
      clearResult: true,
      clearSha256: true,
    );

    expect(retry.status, ChunkStatus.pending);
    expect(retry.workerId, isNull);
    expect(retry.resultPath, isNull);
    expect(retry.sha256, isNull);
  });

  test('render job copyWith can clear an error', () {
    final job = RenderJob(
      id: 'job-1',
      inputPath: '/tmp/input.mp4',
      outputPath: '/tmp/output.mp4',
      durationSeconds: 8,
      width: 1920,
      height: 1080,
      codec: 'h264',
      frameRate: 30,
      chunks: const [],
      status: RenderJobStatus.failed,
      startedAt: DateTime(2026),
      error: 'failed',
    );

    expect(job.copyWith(clearError: true).error, isNull);
  });
}
