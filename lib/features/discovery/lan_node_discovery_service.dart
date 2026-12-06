import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../../core/models/compute_node.dart';
import '../../core/system/hardware_profiler.dart';
import 'node_discovery_service.dart';

class LanNodeDiscoveryService implements NodeDiscoveryService {
  LanNodeDiscoveryService(this._profile);

  final HardwareProfile _profile;
  final _uuid = const Uuid();
  final _nodeController = StreamController<List<ComputeNode>>.broadcast();
  final Map<String, ComputeNode> _registry = {};
  RawDatagramSocket? _socket;
  Timer? _heartbeatTimer;
  NodeStatus _workerStatus = NodeStatus.paused;
  String? _currentChunkId;

  @override
  late final ComputeNode localNode = ComputeNode(
    nodeId: _uuid.v4(),
    hostname: _profile.hostname,
    os: _profile.os,
    cpuCores: _profile.cpuCores,
    ipAddress: _profile.ipAddress,
    httpPort: 0,
    status: _workerStatus,
    lastSeen: DateTime.now(),
  );

  @override
  Stream<List<ComputeNode>> get nodes => _nodeController.stream;

  @override
  Future<void> start() async {
    if (_socket != null) return;
    _socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      45454,
      reuseAddress: true,
    );
    _socket!
      ..broadcastEnabled = true
      ..listen(_handleSocketEvent);
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _sendHeartbeat(),
    );
    _sendHeartbeat();
  }

  void _handleSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _socket;
    if (socket == null) return;
    Datagram? datagram;
    while ((datagram = socket.receive()) != null) {
      try {
        final json =
            jsonDecode(utf8.decode(datagram!.data)) as Map<String, dynamic>;
        final node = ComputeNode.fromJson(json);
        if (node.nodeId == localNode.nodeId) continue;
        _registry[node.nodeId] = ComputeNode(
          nodeId: node.nodeId,
          hostname: node.hostname,
          os: node.os,
          cpuCores: node.cpuCores,
          ipAddress: node.ipAddress.isEmpty
              ? datagram.address.address
              : node.ipAddress,
          httpPort: node.httpPort,
          status: node.status,
          lastSeen: DateTime.now(),
          currentChunkId: node.currentChunkId,
        );
        _expireNodes();
        _emitNodes();
      } on FormatException {
        // Ignore unrelated or malformed LAN broadcast packets.
      } on TypeError {
        // Ignore packets that do not match the discovery protocol.
      }
    }
  }

  void _sendHeartbeat() {
    final socket = _socket;
    if (socket == null) return;
    final heartbeat = {
      ...localNode.toJson(),
      'status': _workerStatus.name.toUpperCase(),
      'currentChunkId': _currentChunkId,
    };
    final bytes = utf8.encode(jsonEncode(heartbeat));
    socket.send(bytes, InternetAddress('255.255.255.255'), 45454);
    _expireNodes();
  }

  void _expireNodes() {
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(seconds: 6));
    final staleIds = _registry.entries
        .where((entry) => entry.value.lastSeen.isBefore(cutoff))
        .map((entry) => entry.key)
        .toList();
    for (final id in staleIds) {
      final node = _registry[id]!;
      if (node.status != NodeStatus.offline) {
        _registry[id] = node.copyWith(status: NodeStatus.offline);
      } else if (now.difference(node.lastSeen) > const Duration(minutes: 1)) {
        _registry.remove(id);
      }
    }
    _emitNodes();
  }

  void _emitNodes() {
    if (!_nodeController.isClosed) {
      final nodes = _registry.values.toList()
        ..sort((a, b) {
          if (a.status == NodeStatus.offline &&
              b.status != NodeStatus.offline) {
            return 1;
          }
          if (b.status == NodeStatus.offline &&
              a.status != NodeStatus.offline) {
            return -1;
          }
          return b.cpuCores.compareTo(a.cpuCores);
        });
      _nodeController.add(nodes);
    }
  }

  @override
  void updateWorkerStatus(NodeStatus status, {String? currentChunkId}) {
    _workerStatus = status;
    _currentChunkId = currentChunkId;
    _sendHeartbeat();
  }

  @override
  Future<void> stop() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _socket?.close();
    _socket = null;
    _registry.clear();
    _emitNodes();
  }

  @override
  void dispose() {
    unawaited(stop());
    _nodeController.close();
  }
}
