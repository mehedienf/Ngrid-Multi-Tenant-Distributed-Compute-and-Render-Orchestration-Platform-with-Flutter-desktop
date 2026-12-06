import '../../core/models/compute_node.dart';
import '../../core/models/render_preset.dart';

class TransportEvent {
  const TransportEvent({
    required this.type,
    required this.nodeId,
    this.chunkId,
    this.progress,
    this.filePath,
    this.sha256,
    this.message,
  });

  final String type;
  final String nodeId;
  final String? chunkId;
  final double? progress;
  final String? filePath;
  final String? sha256;
  final String? message;
}

abstract interface class ComputeTransportService {
  Stream<TransportEvent> get events;
  int? get port;
  String? get connectionToken;
  bool isConnected(String nodeId);
  Future<void> start();
  void registerChunks(Map<String, String> chunkPaths);
  void dispatch({
    required ComputeNode node,
    required String chunkId,
    required RenderPreset preset,
    required double durationSeconds,
  });
  Future<void> stop();
  void dispose();
}
