abstract interface class WorkerTransportService {
  Stream<String> get logs;
  Stream<double> get progress;
  bool get enabled;
  bool get connected;
  String? get currentChunkId;

  Future<void> connect({
    required String host,
    required int port,
    required String token,
  });
  void setActive(bool active);
  void setThreadLimit(int value);
  Future<void> disconnect();
  Future<void> dispose();
}
