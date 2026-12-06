import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../shared/ngrid_app.dart';
import '../../../shared/studio_widgets.dart';
import '../../master_render/master_render_controller.dart';

class WorkerNodeScreen extends StatefulWidget {
  const WorkerNodeScreen({super.key});

  @override
  State<WorkerNodeScreen> createState() => _WorkerNodeScreenState();
}

class _WorkerNodeScreenState extends State<WorkerNodeScreen> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _tokenController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _tokenController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MasterRenderController>();
    final profile = controller.profile;
    final worker = controller.worker;
    final enabled = worker?.enabled ?? false;
    final busy = worker?.currentChunkId != null;
    final logs = controller.workerLogLines;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Worker Node',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 5),
              Text(
                'Join a Master on your LAN and contribute spare compute.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (!controller.ffmpegAvailable &&
                  !controller.isInitializing &&
                  controller.setupInstructions != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: warningAmber.withAlpha(20),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: warningAmber.withAlpha(80)),
                  ),
                  child: Text(
                    'Install FFmpeg and ffprobe before joining: ${controller.setupInstructions}',
                    style: const TextStyle(
                      color: Color(0xFFFCD34D),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 750;
                  final statusCard = _WorkerStatusCard(
                    enabled: enabled,
                    busy: busy,
                    chunkId: worker?.currentChunkId,
                    progress: controller.workerProgress,
                    hostname: profile?.hostname ?? 'Detecting host…',
                    ipAddress: profile?.ipAddress ?? '—',
                    onChanged: controller.setWorkerActive,
                  );
                  final settingsCard = _WorkerSettingsCard(
                    controller: controller,
                    hostController: _hostController,
                    portController: _portController,
                    tokenController: _tokenController,
                  );
                  if (compact) {
                    return Column(
                      children: [
                        statusCard,
                        const SizedBox(height: 16),
                        settingsCard,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: statusCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 6, child: settingsCard),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              StudioPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeading(
                      'FFmpeg execution log',
                      subtitle: '${logs.length} recent messages',
                      trailing: const StatusBadge(
                        label: 'LIVE',
                        color: successGreen,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 245,
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B1220),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: borderColor),
                      ),
                      child: logs.isEmpty
                          ? Center(
                              child: Text(
                                'Waiting for worker activity…',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            )
                          : ListView.builder(
                              controller: _scrollController,
                              itemCount: logs.length,
                              itemBuilder: (context, index) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Text(
                                  logs[index],
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    height: 1.4,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkerStatusCard extends StatelessWidget {
  const _WorkerStatusCard({
    required this.enabled,
    required this.busy,
    required this.chunkId,
    required this.progress,
    required this.hostname,
    required this.ipAddress,
    required this.onChanged,
  });

  final bool enabled;
  final bool busy;
  final String? chunkId;
  final double progress;
  final String hostname;
  final String ipAddress;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? successGreen : const Color(0xFF64748B);
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            'Worker status',
            subtitle: 'Control whether this PC accepts tasks',
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 19),
            decoration: BoxDecoration(
              color: appBackground,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Container(
                  width: 43,
                  height: 43,
                  decoration: BoxDecoration(
                    color: color.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    enabled ? Icons.memory_rounded : Icons.pause_rounded,
                    color: color,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        enabled
                            ? (busy ? 'Rendering task' : 'Ready for work')
                            : 'Worker paused',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        busy
                            ? chunkId!
                            : (enabled
                                  ? 'Broadcasting availability'
                                  : 'Not accepting new tasks'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: onChanged,
                  activeThumbColor: successGreen,
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Icon(Icons.computer_outlined, size: 15, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  hostname,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(ipAddress, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'TASK PROGRESS',
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: busy ? progress : 0,
              minHeight: 7,
              backgroundColor: borderColor,
              color: accentBlue,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            busy
                ? '${(progress * 100).round()}% · $chunkId'
                : 'No active render task',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _WorkerSettingsCard extends StatelessWidget {
  const _WorkerSettingsCard({
    required this.controller,
    required this.hostController,
    required this.portController,
    required this.tokenController,
  });

  final MasterRenderController controller;
  final TextEditingController hostController;
  final TextEditingController portController;
  final TextEditingController tokenController;

  @override
  Widget build(BuildContext context) {
    final maxCores = controller.profile?.cpuCores ?? 1;
    final threadLimit = controller.workerThreadLimit.clamp(1, maxCores);
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            'Worker settings',
            subtitle: 'Connect to a Master and tune resource use',
          ),
          const SizedBox(height: 17),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: hostController,
                  decoration: const InputDecoration(
                    labelText: 'Master IP address',
                    hintText: '192.168.1.12',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    hintText: '45455',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: tokenController,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Master access key',
              hintText: 'Copy from Master Studio',
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 41,
            child: FilledButton.tonalIcon(
              onPressed: controller.worker?.connected == true
                  ? null
                  : () {
                      final port = int.tryParse(portController.text.trim());
                      if (port == null || port < 1 || port > 65535) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Enter a valid port number.'),
                          ),
                        );
                        return;
                      }
                      controller.connectWorker(
                        host: hostController.text.trim(),
                        port: port,
                        token: tokenController.text.trim(),
                      );
                    },
              icon: Icon(
                controller.worker?.connected == true
                    ? Icons.link_rounded
                    : Icons.link_outlined,
                size: 16,
              ),
              label: Text(
                controller.worker?.connected == true
                    ? 'Connected to Master'
                    : 'Connect to Master',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'CPU thread limit',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '$threadLimit / $maxCores cores',
                style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          Slider(
            value: threadLimit.toDouble(),
            min: 1,
            max: maxCores.toDouble(),
            divisions: maxCores > 1 ? maxCores - 1 : null,
            onChanged: (value) =>
                controller.setWorkerThreadLimit(value.round()),
          ),
        ],
      ),
    );
  }
}
