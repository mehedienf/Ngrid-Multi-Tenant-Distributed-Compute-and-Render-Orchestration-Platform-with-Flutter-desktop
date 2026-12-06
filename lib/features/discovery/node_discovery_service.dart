import '../../core/models/compute_node.dart';

abstract interface class NodeDiscoveryService {
  Stream<List<ComputeNode>> get nodes;
  ComputeNode get localNode;
  Future<void> start();
  Future<void> stop();
  void updateWorkerStatus(NodeStatus status, {String? currentChunkId});
  void dispose();
}
