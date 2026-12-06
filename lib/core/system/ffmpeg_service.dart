import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/render_preset.dart';
import '../models/video_chunk.dart';
import 'ffmpeg_binary_resolver.dart';

class VideoMetadata {
  const VideoMetadata({
    required this.durationSeconds,
    required this.width,
    required this.height,
    required this.codec,
    required this.frameRate,
    required this.hasAudio,
  });

  final double durationSeconds;
  final int width;
  final int height;
  final String codec;
  final double frameRate;
  final bool hasAudio;
}

class PreparedVideo {
  const PreparedVideo({
    required this.workspace,
    required this.chunks,
    this.audioPath,
  });

  final Directory workspace;
  final List<VideoChunk> chunks;
  final String? audioPath;
}

class FFmpegService {
  FFmpegService({FFmpegBinaryResolver? binaries})
    : _binaries = binaries ?? FFmpegBinaryResolver();

  final FFmpegBinaryResolver _binaries;
  final Set<Process> _processes = {};

  Future<VideoMetadata> probe(String filePath) async {
    final result = await Process.run(_binaries.ffprobe, [
      '-v',
      'error',
      '-show_entries',
      'format=duration:stream=codec_type,codec_name,width,height,r_frame_rate',
      '-of',
      'json',
      filePath,
    ]);
    if (result.exitCode != 0) {
      throw ProcessException(
        'ffprobe',
        [filePath],
        result.stderr.toString(),
        result.exitCode,
      );
    }

    final data = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final streams = (data['streams'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final video = streams.firstWhere(
      (stream) => stream['codec_type'] == 'video',
      orElse: () => throw const FormatException('No video stream found.'),
    );
    final rateParts = (video['r_frame_rate'] as String? ?? '0/1').split('/');
    final numerator = double.tryParse(rateParts.first) ?? 0;
    final denominator = rateParts.length > 1
        ? double.tryParse(rateParts[1]) ?? 1
        : 1;
    final duration = double.tryParse(
      (data['format'] as Map<String, dynamic>?)?['duration']?.toString() ?? '0',
    );
    if (duration == null || duration <= 0) {
      throw const FormatException('Unable to determine video duration.');
    }

    return VideoMetadata(
      durationSeconds: duration,
      width: (video['width'] as num?)?.toInt() ?? 0,
      height: (video['height'] as num?)?.toInt() ?? 0,
      codec: video['codec_name'] as String? ?? 'Unknown',
      frameRate: denominator == 0 ? 0 : numerator / denominator,
      hasAudio: streams.any((stream) => stream['codec_type'] == 'audio'),
    );
  }

  Future<PreparedVideo> prepare(
    String inputPath,
    double durationSeconds, {
    required String jobId,
    required void Function(String) onLog,
    required void Function(String stage, double progress) onProgress,
  }) async {
    final temp = await getTemporaryDirectory();
    final workspace = Directory(p.join(temp.path, 'ngrid', jobId));
    await workspace.create(recursive: true);
    final chunkPattern = p.join(workspace.path, 'chunk_%03d.mp4');

    onProgress('Splitting video', 0);
    await _run(
      _binaries.ffmpeg,
      [
        '-hide_banner',
        '-y',
        '-i',
        inputPath,
        '-map',
        '0:v:0',
        '-an',
        '-c:v',
        'copy',
        '-f',
        'segment',
        '-segment_time',
        '8',
        '-reset_timestamps',
        '1',
        '-progress',
        'pipe:2',
        '-nostats',
        chunkPattern,
      ],
      onLog: onLog,
      onProgressLine: (line) {
        _reportProgress(line, durationSeconds, 'Splitting video', onProgress);
      },
    );
    final chunkFiles = await workspace
        .list()
        .where(
          (entity) =>
              entity is File && p.basename(entity.path).startsWith('chunk_'),
        )
        .cast<File>()
        .toList();
    chunkFiles.sort((a, b) => a.path.compareTo(b.path));
    if (chunkFiles.isEmpty) {
      throw StateError('FFmpeg did not create any video chunks.');
    }

    String? audioPath;
    try {
      onProgress('Extracting audio', 0);
      // Always encode the source audio to AAC in an M4A container. Copying an
      // arbitrary source stream to .aac makes FFmpeg select the ADTS muxer,
      // which only supports AAC and silently drops common MKV audio codecs.
      final path = p.join(workspace.path, 'audio.m4a');
      await _run(
        _binaries.ffmpeg,
        [
          '-hide_banner',
          '-y',
          '-i',
          inputPath,
          '-map',
          '0:a:0',
          '-vn',
          '-c:a',
          'aac',
          '-b:a',
          '192k',
          '-progress',
          'pipe:2',
          '-nostats',
          path,
        ],
        onLog: onLog,
        onProgressLine: (line) {
          _reportProgress(
            line,
            durationSeconds,
            'Extracting audio',
            onProgress,
          );
        },
      );
      audioPath = path;
    } on ProcessException catch (error) {
      onLog('Audio extraction skipped: ${error.message}');
    }

    final chunks = <VideoChunk>[];
    onProgress('Checking chunks', 0);
    for (var index = 0; index < chunkFiles.length; index++) {
      final fileDuration = await _probeDuration(chunkFiles[index].path);
      chunks.add(
        VideoChunk(
          id: 'chunk_${index.toString().padLeft(3, '0')}',
          index: index,
          path: chunkFiles[index].path,
          durationSeconds: fileDuration > 0
              ? fileDuration
              : (durationSeconds / chunkFiles.length),
        ),
      );
      onProgress('Checking chunks', (index + 1) / chunkFiles.length);
    }
    onLog(
      'Prepared ${chunks.length} chunks from ${durationSeconds.toStringAsFixed(1)} seconds.',
    );
    return PreparedVideo(
      workspace: workspace,
      chunks: chunks,
      audioPath: audioPath,
    );
  }

  void _reportProgress(
    String line,
    double durationSeconds,
    String stage,
    void Function(String stage, double progress) onProgress,
  ) {
    final match = RegExp(r'^out_time_ms=(\d+)$').firstMatch(line);
    if (match == null || durationSeconds <= 0) return;
    final seconds = int.parse(match.group(1)!) / 1000000;
    onProgress(stage, (seconds / durationSeconds).clamp(0, 1));
  }

  Future<void> encode(
    String inputPath,
    String outputPath,
    RenderPreset preset,
    double durationSeconds, {
    required void Function(double) onProgress,
    required void Function(String) onLog,
    bool Function()? shouldCancel,
  }) async {
    final args = <String>[
      '-hide_banner',
      '-y',
      '-i',
      inputPath,
      if (preset.scaleFilter != null) ...['-vf', preset.scaleFilter!],
      '-c:v',
      preset.ffmpegCodec,
      '-crf',
      '${preset.crf}',
      '-threads',
      '${preset.threadLimit}',
      '-an',
      '-progress',
      'pipe:2',
      '-nostats',
      outputPath,
    ];
    await _run(
      _binaries.ffmpeg,
      args,
      onLog: onLog,
      onProgressLine: (line) {
        final match = RegExp(r'(?:time|out_time)=(\d+):(\d+):(\d+(?:\.\d+)?)')
            .firstMatch(line);
        if (match != null && durationSeconds > 0) {
          final seconds =
              int.parse(match.group(1)!) * 3600 +
              int.parse(match.group(2)!) * 60 +
              double.parse(match.group(3)!);
          onProgress((seconds / durationSeconds).clamp(0, 1));
        }
      },
      shouldCancel: shouldCancel,
    );
    onProgress(1);
  }

  Future<void> merge(
    List<VideoChunk> chunks,
    String? audioPath,
    String outputPath,
    String workspacePath, {
    required void Function(String) onLog,
  }) async {
    final listPath = p.join(workspacePath, 'concat_list.txt');
    final list = chunks
        .map((chunk) {
          final normalizedPath = chunk.resultPath!
              .replaceAll('\\', '/')
              .replaceAll("'", "'\\''");
          return "file '$normalizedPath'";
        })
        .join('\n');
    await File(listPath).writeAsString('$list\n');
    await _run(_binaries.ffmpeg, [
      '-hide_banner',
      '-y',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listPath,
      if (audioPath != null) ...['-i', audioPath],
      '-c',
      'copy',
      if (audioPath != null) ...['-shortest'],
      outputPath,
    ], onLog: onLog);
  }

  Future<String> hashFile(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  }

  Future<double> _probeDuration(String filePath) async {
    final result = await Process.run(_binaries.ffprobe, [
      '-v',
      'error',
      '-show_entries',
      'format=duration',
      '-of',
      'default=noprint_wrappers=1:nokey=1',
      filePath,
    ]);
    return double.tryParse((result.stdout as String).trim()) ?? 0;
  }

  Future<void> _run(
    String executable,
    List<String> arguments, {
    required void Function(String) onLog,
    void Function(String)? onProgressLine,
    bool Function()? shouldCancel,
  }) async {
    final process = await Process.start(executable, arguments);
    _processes.add(process);
    final errors = StringBuffer();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (shouldCancel?.call() == true) process.kill();
          errors.writeln(line);
          onLog(line);
          onProgressLine?.call(line);
        });
    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onLog);
    final outputDone = Future.wait([
      stderrDone.asFuture<void>(),
      stdoutDone.asFuture<void>(),
    ]);
    final exitCode = await process.exitCode;
    _processes.remove(process);
    await outputDone;
    if (exitCode != 0) {
      throw ProcessException(
        executable,
        arguments,
        errors.toString(),
        exitCode,
      );
    }
  }

  Future<void> dispose() async {
    final processes = _processes.toList();
    for (final process in processes) {
      process.kill();
    }
    await Future.wait(processes.map((process) => process.exitCode));
    _processes.clear();
  }
}
