enum NodeStatus { idle, busy, paused, offline }

class ComputeNode {
  const ComputeNode({
    required this.nodeId,
    required this.hostname,
    required this.os,
    required this.cpuCores,
    required this.ipAddress,
    required this.httpPort,
    required this.status,
    required this.lastSeen,
    this.currentChunkId,
  });

  final String nodeId;
  final String hostname;
  final String os;
  final int cpuCores;
  final String ipAddress;
  final int httpPort;
  final NodeStatus status;
  final DateTime lastSeen;
  final String? currentChunkId;

  ComputeNode copyWith({
    NodeStatus? status,
    DateTime? lastSeen,
    String? currentChunkId,
    bool clearCurrentChunk = false,
  }) => ComputeNode(
    nodeId: nodeId,
    hostname: hostname,
    os: os,
    cpuCores: cpuCores,
    ipAddress: ipAddress,
    httpPort: httpPort,
    status: status ?? this.status,
    lastSeen: lastSeen ?? this.lastSeen,
    currentChunkId: clearCurrentChunk
        ? null
        : currentChunkId ?? this.currentChunkId,
  );

  factory ComputeNode.fromJson(Map<String, dynamic> json) => ComputeNode(
    nodeId: json['nodeId'] as String,
    hostname: json['hostname'] as String,
    os: json['os'] as String,
    cpuCores: (json['cpuCores'] as num).toInt(),
    ipAddress: json['ipAddress'] as String,
    httpPort: (json['httpPort'] as num).toInt(),
    status: NodeStatus.values.firstWhere(
      (status) => status.name.toUpperCase() == json['status'],
      orElse: () => NodeStatus.idle,
    ),
    lastSeen: DateTime.now(),
    currentChunkId: json['currentChunkId'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'nodeId': nodeId,
    'hostname': hostname,
    'os': os,
    'cpuCores': cpuCores,
    'ipAddress': ipAddress,
    'httpPort': httpPort,
    'status': status.name.toUpperCase(),
    'currentChunkId': currentChunkId,
  };
}
