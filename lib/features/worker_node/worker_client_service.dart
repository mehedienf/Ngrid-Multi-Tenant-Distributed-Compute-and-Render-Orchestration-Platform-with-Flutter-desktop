import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/models/compute_node.dart';
import '../../core/models/render_preset.dart';
import '../../core/system/ffmpeg_service.dart';
import '../discovery/node_discovery_service.dart';
import 'worker_transport_service.dart';

class WorkerClientService implements WorkerTransportService {
  WorkerClientService({required this._ffmpeg, required this._discovery});

  final FFmpegService _ffmpeg;
  final NodeDiscoveryService _discovery;
  final _logs = StreamController<String>.broadcast();
  final _progress = StreamController<double>.broadcast();
  WebSocket? _socket;
  HttpClient? _httpClient;
  bool _enabled = false;
  bool _paused = false;
  int? _threadLimit;
  String? _currentChunkId;
  bool _cancelRequested = false;

  @override
  Stream<String> get logs => _logs.stream;
  @override
  Stream<double> get progress => _progress.stream;
  @override
  bool get enabled => _enabled;
  @override
  bool get connected => _socket != null;
  @override
  String? get currentChunkId => _currentChunkId;

  @override
  Future<void> connect({
    required String host,
    required int port,
    required String token,
  }) async {
    await disconnect();
    final socket = await WebSocket.connect(
      'ws://$host:$port/ws',
      headers: {'x-ngrid-token': token},
    );
    _socket = socket;
    _enabled = true;
    _paused = false;
    _httpClient = HttpClient();
    _cancelRequested = false;
    _discovery.updateWorkerStatus(NodeStatus.idle);
    socket.add(
      jsonEncode({'type': 'hello', 'nodeId': _discovery.localNode.nodeId}),
    );
    socket.listen(
      (message) {
        unawaited(_handleMessage(message.toString()));
      },
      onDone: () {
        final wasEnabled = _enabled;
        _socket = null;
        _enabled = false;
        _paused = true;
        _httpClient?.close(force: true);
        _httpClient = null;
        _currentChunkId = null;
        _discovery.updateWorkerStatus(NodeStatus.paused);
        if (wasEnabled) _log('Disconnected from master.');
      },
      onError: (Object error) {
        _enabled = false;
        _paused = true;
        _discovery.updateWorkerStatus(NodeStatus.paused);
        _log('Master connection error: $error');
      },
      cancelOnError: true,
    );
    _log('Connected to master at $host:$port.');
  }

  Future<void> _handleMessage(String message) async {
    File? input;
    File? output;
    try {
      final data = jsonDecode(message) as Map<String, dynamic>;
      if (data['type'] != 'assignment' || !_enabled || _paused) return;
      final chunkId = data['chunkId'] as String;
      _currentChunkId = chunkId;
      if (!_progress.isClosed) _progress.add(0);
      _discovery.updateWorkerStatus(NodeStatus.busy, currentChunkId: chunkId);
      final temp = await getTemporaryDirectory();
      final workDirectory = Directory(
        p.join(temp.path, 'ngrid-worker', _discovery.localNode.nodeId),
      );
      await workDirectory.create(recursive: true);
      input = File(p.join(workDirectory.path, '$chunkId-input.mp4'));
      output = File(p.join(workDirectory.path, '$chunkId-output.mp4'));

      _log('Downloading $chunkId...');
      await _download(data['downloadUrl'] as String, input);
      _log('Encoding $chunkId...');
      final requestedPreset = RenderPreset.fromJson(
        data['preset'] as Map<String, dynamic>,
      );
      await _ffmpeg.encode(
        input.path,
        output.path,
        RenderPreset(
          resolution: requestedPreset.resolution,
          codec: requestedPreset.codec,
          crf: requestedPreset.crf,
          threadLimit: _threadLimit ?? requestedPreset.threadLimit,
        ),
        (data['durationSeconds'] as num).toDouble(),
        onProgress: (value) {
          if (!_progress.isClosed) _progress.add(value);
          _socket?.add(
            jsonEncode({
              'type': 'progress',
              'chunkId': chunkId,
              'progress': value,
            }),
          );
        },
        onLog: _log,
        shouldCancel: () => _cancelRequested || !_enabled || _paused,
      );
      if (_cancelRequested || !_enabled || _paused) return;
      _log('Uploading $chunkId...');
      await _upload(
        data['resultUrl'] as String,
        output,
        data['token'] as String,
        chunkId,
      );
      _log('Finished $chunkId.');
    } on ProcessException catch (error) {
      _log('FFmpeg failed: ${error.message}');
      _sendFailure(error.toString());
    } on SocketException catch (error) {
      _log('Network transfer failed: $error');
      _sendFailure(error.toString());
    } catch (error) {
      _log('Task failed: $error');
      _sendFailure(error.toString());
    } finally {
      if (input != null && await input.exists()) await input.delete();
      if (output != null && await output.exists()) await output.delete();
      _currentChunkId = null;
      if (_enabled) {
        _discovery.updateWorkerStatus(
          _paused ? NodeStatus.paused : NodeStatus.idle,
        );
      }
    }
  }

  Future<void> _download(String url, File destination) async {
    final client = _httpClient;
    if (client == null) throw StateError('Worker is disconnected.');
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Chunk download returned HTTP ${response.statusCode}.',
      );
    }
    final sink = destination.openWrite();
    await response.pipe(sink);
  }

  Future<void> _upload(
    String url,
    File file,
    String token,
    String chunkId,
  ) async {
    final client = _httpClient;
    if (client == null) throw StateError('Worker is disconnected.');
    final digest = await _ffmpeg.hashFile(file.path);
    final request = await client.postUrl(Uri.parse(url));
    request.headers
      ..set('x-ngrid-token', token)
      ..set('x-ngrid-sha256', digest)
      ..set('x-ngrid-node', _discovery.localNode.nodeId)
      ..contentLength = await file.length();
    await request.addStream(file.openRead());
    final response = await request.close();
    if (response.statusCode != HttpStatus.created) {
      final body = await utf8.decoder.bind(response).join();
      throw HttpException(
        'Chunk upload returned HTTP ${response.statusCode}: $body',
      );
    }
  }

  void _sendFailure(String message) {
    _socket?.add(
      jsonEncode({
        'type': 'failure',
        'chunkId': _currentChunkId,
        'message': message,
      }),
    );
  }

  @override
  void setActive(bool active) {
    _enabled = active;
    _paused = !active;
    if (!active) _cancelRequested = true;
    if (!active && _currentChunkId == null) {
      _discovery.updateWorkerStatus(NodeStatus.paused);
    } else if (active && _currentChunkId == null) {
      _discovery.updateWorkerStatus(NodeStatus.idle);
    }
  }

  @override
  void setThreadLimit(int value) {
    _threadLimit = value;
  }

  void setPaused(bool paused) {
    _paused = paused;
    _enabled = !paused;
    if (paused) _cancelRequested = true;
    if (_currentChunkId == null) {
      _discovery.updateWorkerStatus(
        paused ? NodeStatus.paused : NodeStatus.idle,
      );
    }
  }

  void _log(String line) {
    if (!_logs.isClosed) _logs.add(line);
  }

  @override
  Future<void> disconnect() async {
    _enabled = false;
    _paused = true;
    _cancelRequested = true;
    _discovery.updateWorkerStatus(NodeStatus.paused);
    await _socket?.close(WebSocketStatus.goingAway);
    _socket = null;
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _logs.close();
    await _progress.close();
  }
}
