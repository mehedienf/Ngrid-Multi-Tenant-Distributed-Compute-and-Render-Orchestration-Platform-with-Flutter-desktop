import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/models/compute_node.dart';
import '../../core/models/render_job.dart';
import '../../core/models/render_preset.dart';
import '../../core/models/video_chunk.dart';
import '../../core/system/ffmpeg_service.dart';
import '../../core/system/hardware_profiler.dart';
import '../discovery/lan_node_discovery_service.dart';
import '../discovery/node_discovery_service.dart';
import '../worker_node/worker_client_service.dart';
import '../worker_node/worker_transport_service.dart';
import 'compute_transport_service.dart';
import 'lan_orchestrator_server.dart';

class MasterRenderController extends ChangeNotifier {
  final _uuid = const Uuid();
  final _ffmpeg = FFmpegService();
  final _profiler = HardwareProfiler();
  final _logLines = <String>[];
  final _workerLogLines = <String>[];
  StreamSubscription<List<ComputeNode>>? _nodesSubscription;
  StreamSubscription<TransportEvent>? _transportSubscription;
  StreamSubscription<double>? _workerProgressSubscription;
  StreamSubscription<String>? _workerLogSubscription;
  Timer? _schedulerTimer;
  HardwareProfile? profile;
  NodeDiscoveryService? discovery;
  WorkerTransportService? worker;
  ComputeTransportService? transport;
  List<ComputeNode> nodes = [];
  VideoMetadata? metadata;
  RenderJob? job;
  RenderPreset preset = const RenderPreset();
  String? inputPath;
  String? outputPath;
  String? errorMessage;
  String? setupInstructions;
  bool isInitializing = true;
  bool isPreparing = false;
  String? preparationStage;
  double preparationProgress = 0;
  bool useLocalWorker = true;
  bool isMasterMode = true;
  int workerThreadLimit = 1;
  double workerProgress = 0;
  DateTime? _renderStartedAt;
  double? _renderElapsedSeconds;
  String? _workspacePath;
  String? _audioPath;
  final Map<String, int> _attempts = {};
  final Map<String, DateTime> _assignedAt = {};
  final Set<String> _localAssignments = {};

  List<String> get logLines => List.unmodifiable(_logLines);
  List<String> get workerLogLines => List.unmodifiable(_workerLogLines);
  int get completedChunks =>
      job?.chunks
          .where((chunk) => chunk.status == ChunkStatus.complete)
          .length ??
      0;
  int get totalChunks => job?.chunks.length ?? 0;
  String workerName(String? nodeId) {
    if (nodeId == null) return 'Waiting for worker';
    if (nodeId == discovery?.localNode.nodeId) return 'This PC';
    return nodes.where((node) => node.nodeId == nodeId).firstOrNull?.hostname ??
        'Worker offline';
  }

  double get elapsedSeconds {
    final frozen = _renderElapsedSeconds;
    if (frozen != null) return frozen;
    final startedAt = _renderStartedAt;
    return startedAt == null
        ? 0
        : DateTime.now().difference(startedAt).inMilliseconds / 1000;
  }

  double get speedup => job != null && elapsedSeconds > 0
      ? job!.durationSeconds / elapsedSeconds
      : 0;
  bool get ffmpegAvailable => profile?.mediaToolsAvailable ?? false;
  bool get isRenderActive =>
      job?.status == RenderJobStatus.rendering ||
      job?.status == RenderJobStatus.merging;

  Future<void> initialize() async {
    try {
      profile = await _profiler.inspect();
      workerThreadLimit = profile!.cpuCores.clamp(1, 64);
      preset = RenderPreset(threadLimit: (profile!.cpuCores - 1).clamp(1, 64));
      if (!profile!.mediaToolsAvailable) {
        setupInstructions = _profiler.installInstructions;
      }
      discovery = LanNodeDiscoveryService(profile!);
      transport = LanOrchestratorServer(advertisedAddress: profile!.ipAddress);
      worker = WorkerClientService(ffmpeg: _ffmpeg, discovery: discovery!);
      worker!.setThreadLimit(workerThreadLimit);
      _workerProgressSubscription = worker!.progress.listen((value) {
        workerProgress = value;
        notifyListeners();
      });
      _workerLogSubscription = worker!.logs.listen(_logWorker);
      _nodesSubscription = discovery!.nodes.listen((value) {
        nodes = value;
        _recoverTimedOutChunks();
        _schedule();
        notifyListeners();
      });
      _transportSubscription = transport!.events.listen(_handleTransportEvent);
      await discovery!.start();
      _schedulerTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _recoverTimedOutChunks();
        _schedule();
        notifyListeners();
      });
    } catch (error) {
      errorMessage = 'Startup failed: $error';
    } finally {
      isInitializing = false;
      notifyListeners();
    }
  }

  void setMode(bool masterMode) {
    isMasterMode = masterMode;
    notifyListeners();
  }

  void setUseLocalWorker(bool value) {
    useLocalWorker = value;
    _schedule();
    notifyListeners();
  }

  void updatePreset(RenderPreset value) {
    preset = value;
    notifyListeners();
  }

  void setWorkerThreadLimit(int value) {
    workerThreadLimit = value;
    worker?.setThreadLimit(value);
    notifyListeners();
  }

  Future<void> pickVideo() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp4', 'mov', 'mkv'],
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path != null) await selectVideoPath(path);
  }

  Future<void> selectVideoPath(String path) async {
    if (isPreparing || isRenderActive) return;
    errorMessage = null;
    if (!const [
      '.mp4',
      '.mov',
      '.mkv',
    ].contains(p.extension(path).toLowerCase())) {
      errorMessage = 'Choose an MP4, MOV, or MKV video file.';
      notifyListeners();
      return;
    }
    if (!ffmpegAvailable) {
      errorMessage = setupInstructions ?? 'FFmpeg and ffprobe are required.';
      notifyListeners();
      return;
    }
    try {
      final result = await _ffmpeg.probe(path);
      inputPath = path;
      metadata = result;
      job = null;
      _log(
        'Loaded ${p.basename(path)} · ${result.width}×${result.height} · ${_formatDuration(result.durationSeconds)}.',
      );
      notifyListeners();
    } catch (error) {
      errorMessage = 'Could not read video metadata: $error';
      notifyListeners();
    }
  }

  Future<void> startRender() async {
    if (isRenderActive) return;
    final currentPath = inputPath;
    final currentMetadata = metadata;
    if (currentPath == null || currentMetadata == null) {
      errorMessage = 'Choose a video before starting a render.';
      notifyListeners();
      return;
    }
    if (!ffmpegAvailable) return;
    errorMessage = null;
    try {
      final selectedOutput = await FilePicker.platform.saveFile(
        dialogTitle: 'Save rendered video',
        fileName: '${p.basenameWithoutExtension(currentPath)}_ngrid.mp4',
        type: FileType.video,
      );
      if (selectedOutput == null) return;
      isPreparing = true;
      notifyListeners();
      final finalOutput = p.extension(selectedOutput).toLowerCase() == '.mp4'
          ? selectedOutput
          : '$selectedOutput.mp4';
      if (p.normalize(finalOutput) == p.normalize(currentPath) ||
          (await File(finalOutput).exists() &&
              await FileSystemEntity.identical(finalOutput, currentPath))) {
        throw StateError('The output file cannot overwrite the source video.');
      }
      outputPath = finalOutput;
      final id = _uuid.v4();
      final prepared = await _ffmpeg.prepare(
        currentPath,
        currentMetadata.durationSeconds,
        jobId: id,
        onLog: _log,
        onProgress: (stage, progress) {
          preparationStage = stage;
          preparationProgress = progress;
          notifyListeners();
        },
      );
      _workspacePath = prepared.workspace.path;
      _audioPath = prepared.audioPath;
      job = RenderJob(
        id: id,
        inputPath: currentPath,
        outputPath: finalOutput,
        durationSeconds: currentMetadata.durationSeconds,
        width: currentMetadata.width,
        height: currentMetadata.height,
        codec: currentMetadata.codec,
        frameRate: currentMetadata.frameRate,
        chunks: prepared.chunks,
        status: RenderJobStatus.rendering,
        startedAt: DateTime.now(),
      );
      _attempts.clear();
      _assignedAt.clear();
      _localAssignments.clear();
      _renderStartedAt = DateTime.now();
      _renderElapsedSeconds = null;
      await transport!.start();
      transport!.registerChunks({
        for (final chunk in prepared.chunks) chunk.id: chunk.path,
      });
      _log('Prepared ${prepared.chunks.length} keyframe-aligned chunks.');
      _schedule();
    } catch (error) {
      _freezeRenderElapsed();
      errorMessage = 'Could not start render: $error';
      if (job != null) job = job!.copyWith(status: RenderJobStatus.failed);
      _log(errorMessage!);
    } finally {
      isPreparing = false;
      preparationStage = null;
      preparationProgress = 0;
      notifyListeners();
    }
  }

  void _schedule() {
    final currentJob = job;
    if (currentJob == null || currentJob.status != RenderJobStatus.rendering) {
      return;
    }
    final candidates = nodes
        .where(
          (node) =>
              node.status == NodeStatus.idle &&
              transport!.isConnected(node.nodeId) &&
              !_hasAssignment(node.nodeId),
        )
        .toList();
    final localLimit = _localWorkerConcurrency;
    if (useLocalWorker) {
      final availableLocalSlots = localLimit - _localAssignments.length;
      for (var index = 0; index < availableLocalSlots; index++) {
        candidates.add(discovery!.localNode.copyWith(status: NodeStatus.idle));
      }
    }
    candidates.sort((a, b) => b.cpuCores.compareTo(a.cpuCores));
    for (final node in candidates) {
      final chunk = _nextPendingChunk();
      if (chunk == null) break;
      if (node.nodeId == discovery!.localNode.nodeId) {
        _setChunk(
          chunk.copyWith(status: ChunkStatus.processing, workerId: node.nodeId),
        );
        _attempts[chunk.id] = (_attempts[chunk.id] ?? 0) + 1;
        _assignedAt[chunk.id] = DateTime.now();
        _localAssignments.add(chunk.id);
        unawaited(_renderLocally(chunk));
        continue;
      }
      _setChunk(
        chunk.copyWith(status: ChunkStatus.processing, workerId: node.nodeId),
      );
      _attempts[chunk.id] = (_attempts[chunk.id] ?? 0) + 1;
      _assignedAt[chunk.id] = DateTime.now();
      transport!.dispatch(
        node: node,
        chunkId: chunk.id,
        preset: preset,
        durationSeconds: chunk.durationSeconds,
      );
      _log('Assigned ${chunk.id} to ${node.hostname}.');
    }
    final latestJob = job;
    if (latestJob != null &&
        latestJob.chunks.every(
          (chunk) => chunk.status == ChunkStatus.complete,
        )) {
      unawaited(_merge());
    } else if (latestJob != null &&
        latestJob.chunks.every(
          (chunk) =>
              chunk.status == ChunkStatus.complete ||
              chunk.status == ChunkStatus.failed,
        ) &&
        latestJob.chunks.any((chunk) => chunk.status == ChunkStatus.failed)) {
      _freezeRenderElapsed();
      job = latestJob.copyWith(
        status: RenderJobStatus.failed,
        error: 'One or more chunks exhausted their retry attempts.',
      );
      errorMessage = job!.error;
    }
    notifyListeners();
  }

  VideoChunk? _nextPendingChunk() {
    for (final chunk in job!.chunks) {
      if (chunk.status == ChunkStatus.pending &&
          (_attempts[chunk.id] ?? 0) < 3) {
        return chunk;
      }
    }
    return null;
  }

  int get _localWorkerConcurrency {
    final cores = profile?.cpuCores ?? 1;
    final threads = preset.threadLimit.clamp(1, cores);
    return (cores / threads).floor().clamp(1, 8);
  }

  bool _hasAssignment(String nodeId) =>
      job?.chunks.any(
        (chunk) =>
            chunk.status == ChunkStatus.processing && chunk.workerId == nodeId,
      ) ??
      false;

  Future<void> _renderLocally(VideoChunk chunk) async {
    String? failure;
    try {
      final directory = Directory(p.join(_workspacePath!, 'results'));
      await directory.create(recursive: true);
      final resultPath = p.join(directory.path, '${chunk.id}.mp4');
      await _ffmpeg.encode(
        chunk.path,
        resultPath,
        preset,
        chunk.durationSeconds,
        onProgress: (progress) {
          _setChunkById(
            chunk.id,
            (value) => value.copyWith(progress: progress),
          );
        },
        onLog: _log,
      );
      final hash = await _ffmpeg.hashFile(resultPath);
      _completeChunk(chunk.id, resultPath, hash);
    } catch (error) {
      failure = error.toString();
    } finally {
      _localAssignments.remove(chunk.id);
    }
    if (failure != null) _failChunk(chunk.id, failure);
    _schedule();
  }

  void _handleTransportEvent(TransportEvent event) {
    switch (event.type) {
      case 'progress':
        if (event.chunkId != null && event.progress != null) {
          _setChunkById(
            event.chunkId!,
            (chunk) => chunk.copyWith(progress: event.progress!.clamp(0, 1)),
          );
        }
      case 'result':
        if (event.chunkId != null && event.filePath != null) {
          unawaited(_verifyAndComplete(event));
        }
      case 'failure':
        if (event.chunkId != null) {
          _failChunk(event.chunkId!, event.message ?? 'Worker failed.');
        }
      case 'disconnect':
        _recoverWorker(event.nodeId);
      default:
        break;
    }
    _schedule();
    notifyListeners();
  }

  Future<void> _verifyAndComplete(TransportEvent event) async {
    try {
      final actual = await _ffmpeg.hashFile(event.filePath!);
      if (actual != event.sha256) {
        throw StateError('Received result SHA-256 does not match.');
      }
      _completeChunk(event.chunkId!, event.filePath!, actual);
    } catch (error) {
      _failChunk(event.chunkId!, error.toString());
    }
  }

  void _completeChunk(String chunkId, String resultPath, String hash) {
    _setChunkById(
      chunkId,
      (chunk) => chunk.copyWith(
        status: ChunkStatus.complete,
        progress: 1,
        resultPath: resultPath,
        sha256: hash,
      ),
    );
    _assignedAt.remove(chunkId);
    _log('Verified $chunkId · SHA-256 $hash.');
    _schedule();
  }

  void _failChunk(String chunkId, String message) {
    _assignedAt.remove(chunkId);
    _localAssignments.remove(chunkId);
    _setChunkById(
      chunkId,
      (chunk) => chunk.copyWith(
        status: (_attempts[chunkId] ?? 0) >= 3
            ? ChunkStatus.failed
            : ChunkStatus.pending,
        progress: 0,
        clearWorker: true,
        clearResult: true,
        clearSha256: true,
      ),
    );
    _log('$chunkId failed: $message');
    _schedule();
  }

  void _recoverTimedOutChunks() {
    final now = DateTime.now();
    for (final chunk in job?.chunks ?? const <VideoChunk>[]) {
      if (chunk.status != ChunkStatus.processing ||
          _localAssignments.contains(chunk.id)) {
        continue;
      }
      final assigned = _assignedAt[chunk.id];
      final workerNode = nodes
          .where((node) => node.nodeId == chunk.workerId)
          .firstOrNull;
      final disconnected =
          workerNode == null ||
          now.difference(workerNode.lastSeen) > const Duration(seconds: 8);
      final assignmentAge = assigned == null
          ? Duration.zero
          : now.difference(assigned);
      if (assignmentAge > const Duration(seconds: 8) &&
          (disconnected || assignmentAge > const Duration(minutes: 10))) {
        _log('Reassigning ${chunk.id} after worker timeout.');
        _failChunk(chunk.id, 'Worker missed its heartbeat.');
      }
    }
  }

  void _recoverWorker(String nodeId) {
    for (final chunk in job?.chunks ?? const <VideoChunk>[]) {
      if (chunk.workerId == nodeId && chunk.status == ChunkStatus.processing) {
        _failChunk(chunk.id, 'Worker disconnected.');
      }
    }
  }

  Future<void> _merge() async {
    final currentJob = job;
    if (currentJob == null || currentJob.status != RenderJobStatus.rendering) {
      return;
    }
    job = currentJob.copyWith(status: RenderJobStatus.merging);
    notifyListeners();
    try {
      final chunks = [...currentJob.chunks]
        ..sort((a, b) => a.index.compareTo(b.index));
      await _ffmpeg.merge(
        chunks,
        _audioPath,
        currentJob.outputPath,
        _workspacePath!,
        onLog: _log,
      );
      _freezeRenderElapsed();
      job = job!.copyWith(status: RenderJobStatus.complete);
      _log('Render complete: ${currentJob.outputPath}');
      await transport?.stop();
      final workspace = _workspacePath;
      if (workspace != null) {
        final directory = Directory(workspace);
        if (await directory.exists()) await directory.delete(recursive: true);
      }
      _workspacePath = null;
      _audioPath = null;
    } catch (error) {
      _freezeRenderElapsed();
      job = job!.copyWith(
        status: RenderJobStatus.failed,
        error: error.toString(),
      );
      errorMessage = 'Could not merge render output: $error';
      _log(errorMessage!);
    }
    notifyListeners();
  }

  void _freezeRenderElapsed() {
    final startedAt = _renderStartedAt;
    if (startedAt != null && _renderElapsedSeconds == null) {
      _renderElapsedSeconds =
          DateTime.now().difference(startedAt).inMilliseconds / 1000;
    }
  }

  void _setChunk(VideoChunk replacement) {
    _setChunkById(replacement.id, (_) => replacement);
  }

  void _setChunkById(String id, VideoChunk Function(VideoChunk chunk) update) {
    final current = job;
    if (current == null) return;
    final chunks = current.chunks
        .map((chunk) => chunk.id == id ? update(chunk) : chunk)
        .toList();
    job = current.copyWith(chunks: chunks);
    notifyListeners();
  }

  Future<void> connectWorker({
    required String host,
    required int port,
    required String token,
  }) async {
    try {
      await worker!.connect(host: host, port: port, token: token);
      errorMessage = null;
    } catch (error) {
      errorMessage = 'Could not connect to Master: $error';
    }
    notifyListeners();
  }

  void setWorkerActive(bool active) {
    worker?.setActive(active);
    notifyListeners();
  }

  String formatDuration(double seconds) => _formatDuration(seconds);

  void _log(String line) {
    _logLines.add(line);
    if (_logLines.length > 500) _logLines.removeAt(0);
    notifyListeners();
  }

  void _logWorker(String line) {
    _workerLogLines.add(line);
    if (_workerLogLines.length > 500) _workerLogLines.removeAt(0);
    notifyListeners();
  }

  String _formatDuration(double seconds) {
    final duration = Duration(seconds: seconds.round());
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final remainder = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return duration.inHours > 0
        ? '$hours:$minutes:$remainder'
        : '$minutes:$remainder';
  }

  @override
  void dispose() {
    _schedulerTimer?.cancel();
    unawaited(_nodesSubscription?.cancel());
    unawaited(_transportSubscription?.cancel());
    unawaited(_workerProgressSubscription?.cancel());
    unawaited(_workerLogSubscription?.cancel());
    unawaited(_disposeResources());
    super.dispose();
  }

  Future<void> _disposeResources() async {
    await worker?.dispose();
    await discovery?.stop();
    discovery?.dispose();
    await transport?.stop();
    transport?.dispose();
    await _ffmpeg.dispose();
    final workspace = _workspacePath;
    if (workspace != null) {
      final directory = Directory(workspace);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }
}
