import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/compute_node.dart';
import '../../core/models/render_preset.dart';
import 'compute_transport_service.dart';

class LanOrchestratorServer implements ComputeTransportService {
  LanOrchestratorServer({required this.advertisedAddress});

  final String advertisedAddress;
  final _uuid = const Uuid();
  final _events = StreamController<TransportEvent>.broadcast();
  final _chunkPaths = <String, String>{};
  final _workers = <String, WebSocket>{};
  final _assignedWorkers = <String, String>{};
  HttpServer? _server;
  Directory? _resultsDirectory;
  String? _token;

  @override
  Stream<TransportEvent> get events => _events.stream;

  @override
  int? get port => _server?.port;

  @override
  String? get connectionToken => _token;

  @override
  bool isConnected(String nodeId) => _workers.containsKey(nodeId);

  @override
  Future<void> start() async {
    if (_server != null) return;
    final temp = await getTemporaryDirectory();
    _token = _uuid.v4();
    _resultsDirectory = Directory(
      p.join(temp.path, 'ngrid', 'results', _token!),
    );
    await _resultsDirectory!.create(recursive: true);
    _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server!.listen(
      _handleRequest,
      onError: (Object error, StackTrace stack) {
        if (!_events.isClosed) {
          _events.add(TransportEvent(type: 'serverError', nodeId: ''));
        }
      },
    );
  }

  @override
  void registerChunks(Map<String, String> chunkPaths) {
    _chunkPaths
      ..clear()
      ..addAll(chunkPaths);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final segments = request.uri.pathSegments;
      if (request.uri.path == '/ws') {
        await _handleWebSocket(request);
      } else if (segments.length == 2 && segments.first == 'chunks') {
        await _serveChunk(request, segments[1]);
      } else if (segments.length == 2 && segments.first == 'results') {
        await _receiveResult(request, segments[1]);
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    } on SocketException {
      await request.response.close();
    } catch (error) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write('Transfer failed: $error');
      await request.response.close();
    }
  }

  Future<void> _serveChunk(HttpRequest request, String chunkId) async {
    if (request.method != 'GET' ||
        request.uri.queryParameters['token'] != _token) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    if (!RegExp(r'^chunk_\d{3,}$').hasMatch(chunkId)) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    final filePath = _chunkPaths[chunkId];
    if (filePath == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final file = File(filePath);
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    request.response.headers.contentType = ContentType('video', 'mp4');
    request.response.contentLength = await file.length();
    await request.response.addStream(file.openRead());
    await request.response.close();
  }

  Future<void> _receiveResult(HttpRequest request, String chunkId) async {
    if (request.method != 'POST' ||
        request.headers.value('x-ngrid-token') != _token) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    if (!RegExp(r'^chunk_\d{3,}$').hasMatch(chunkId) ||
        !_chunkPaths.containsKey(chunkId)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final nodeId = request.headers.value('x-ngrid-node') ?? '';
    if (_assignedWorkers[chunkId] != nodeId) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    final directory = _resultsDirectory;
    if (directory == null) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    final tempPath = p.join(directory.path, '$chunkId-${_uuid.v4()}.part');
    final outputPath = p.join(directory.path, '$chunkId.mp4');
    final sink = File(tempPath).openWrite();
    await request.forEach(sink.add);
    await sink.flush();
    await sink.close();
    final actualHash = await _hashFile(tempPath);
    final expectedHash = request.headers.value('x-ngrid-sha256');
    if (expectedHash == null || actualHash != expectedHash) {
      await File(tempPath).delete();
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write('SHA-256 verification failed.');
      await request.response.close();
      return;
    }
    await File(tempPath).rename(outputPath);
    _assignedWorkers.remove(chunkId);
    request.response.statusCode = HttpStatus.created;
    await request.response.close();
    if (!_events.isClosed) {
      _events.add(
        TransportEvent(
          type: 'result',
          nodeId: nodeId,
          chunkId: chunkId,
          filePath: outputPath,
          sha256: actualHash,
        ),
      );
    }
  }

  Future<void> _handleWebSocket(HttpRequest request) async {
    if (request.method != 'GET' ||
        request.headers.value('x-ngrid-token') != _token) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    String? nodeId;
    socket.listen(
      (message) {
        try {
          if (message is! String) {
            socket.close(WebSocketStatus.invalidFramePayloadData);
            return;
          }
          final data = jsonDecode(message) as Map<String, dynamic>;
          if (data['type'] == 'hello') {
            nodeId = data['nodeId'] as String?;
            if (nodeId != null) _workers[nodeId!] = socket;
          } else if (nodeId != null && data['type'] == 'progress') {
            if (data['chunkId'] is String &&
                _assignedWorkers[data['chunkId']] == nodeId &&
                !_events.isClosed) {
              _events.add(
                TransportEvent(
                  type: 'progress',
                  nodeId: nodeId!,
                  chunkId: data['chunkId'] as String?,
                  progress: (data['progress'] as num?)?.toDouble(),
                ),
              );
            }
          } else if (nodeId != null && data['type'] == 'failure') {
            if (data['chunkId'] is String &&
                _assignedWorkers[data['chunkId']] == nodeId &&
                !_events.isClosed) {
              _events.add(
                TransportEvent(
                  type: 'failure',
                  nodeId: nodeId!,
                  chunkId: data['chunkId'] as String?,
                  message: data['message'] as String?,
                ),
              );
            }
          }
        } on FormatException {
          socket.close(WebSocketStatus.invalidFramePayloadData);
        } on TypeError {
          socket.close(WebSocketStatus.invalidFramePayloadData);
        }
      },
      onDone: () => _removeWorker(nodeId, socket),
      onError: (Object _) => _removeWorker(nodeId, socket),
      cancelOnError: true,
    );
  }

  void _removeWorker(String? nodeId, WebSocket socket) {
    if (nodeId == null) return;
    if (identical(_workers[nodeId], socket)) {
      _workers.remove(nodeId);
      _assignedWorkers.removeWhere((_, workerId) => workerId == nodeId);
    }
    if (!_events.isClosed) {
      _events.add(TransportEvent(type: 'disconnect', nodeId: nodeId));
    }
  }

  @override
  void dispatch({
    required ComputeNode node,
    required String chunkId,
    required RenderPreset preset,
    required double durationSeconds,
  }) {
    final worker = _workers[node.nodeId];
    if (worker == null || _server == null || _token == null) return;
    _assignedWorkers[chunkId] = node.nodeId;
    worker.add(
      jsonEncode({
        'type': 'assignment',
        'chunkId': chunkId,
        'durationSeconds': durationSeconds,
        'preset': preset.toJson(),
        'downloadUrl':
            'http://$advertisedAddress:${_server!.port}/chunks/$chunkId?token=$_token',
        'resultUrl':
            'http://$advertisedAddress:${_server!.port}/results/$chunkId',
        'token': _token,
      }),
    );
  }

  Future<String> _hashFile(String path) async {
    return (await sha256.bind(File(path).openRead()).first).toString();
  }

  @override
  Future<void> stop() async {
    for (final socket in _workers.values.toSet()) {
      await socket.close(WebSocketStatus.goingAway);
    }
    _workers.clear();
    _assignedWorkers.clear();
    await _server?.close(force: true);
    _server = null;
    _chunkPaths.clear();
    final results = _resultsDirectory;
    _resultsDirectory = null;
    if (results != null && await results.exists()) {
      await results.delete(recursive: true);
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    _events.close();
  }
}
