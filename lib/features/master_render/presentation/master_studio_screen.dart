import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../core/models/compute_node.dart';
import '../../../core/models/render_job.dart';
import '../../../core/models/render_preset.dart';
import '../../../core/models/video_chunk.dart';
import '../../../shared/ngrid_app.dart';
import '../../../shared/studio_widgets.dart';
import '../master_render_controller.dart';

class MasterStudioScreen extends StatelessWidget {
  const MasterStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MasterRenderController>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 850;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 16 : 28,
            vertical: 22,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _WelcomeHeader(controller: controller),
                  if (controller.setupInstructions != null) ...[
                    const SizedBox(height: 16),
                    _Notice(
                      icon: Icons.warning_amber_rounded,
                      color: warningAmber,
                      title: 'FFmpeg setup required',
                      message: controller.setupInstructions!,
                    ),
                  ],
                  if (controller.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    _Notice(
                      icon: Icons.error_outline_rounded,
                      color: const Color(0xFFF87171),
                      title: 'Something needs attention',
                      message: controller.errorMessage!,
                    ),
                  ],
                  const SizedBox(height: 18),
                  if (compact)
                    Column(
                      children: [
                        _VideoInputCard(controller: controller),
                        const SizedBox(height: 16),
                        _PresetCard(controller: controller),
                      ],
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _VideoInputCard(controller: controller),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 5,
                          child: _PresetCard(controller: controller),
                        ),
                      ],
                    ),
                  const SizedBox(height: 18),
                  _MasterConnectionCard(controller: controller),
                  const SizedBox(height: 18),
                  _NodesPanel(controller: controller),
                  const SizedBox(height: 18),
                  _ChunksPanel(controller: controller),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final job = controller.job;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Master Studio',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 5),
              Text(
                'Turn your LAN into a distributed render farm.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        if (job != null) ...[
          SmallStat(
            label: 'elapsed',
            value: controller.formatDuration(controller.elapsedSeconds),
            icon: Icons.timer_outlined,
          ),
          const SizedBox(width: 20),
          if (job.status == RenderJobStatus.complete)
            SmallStat(
              label: 'speedup',
              value: '${controller.speedup.toStringAsFixed(1)}×',
              icon: Icons.bolt_rounded,
              color: warningAmber,
            ),
        ],
      ],
    );
  }
}

class _VideoInputCard extends StatelessWidget {
  const _VideoInputCard({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final metadata = controller.metadata;
    final path = controller.inputPath;
    return StudioPanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          DropTarget(
            onDragDone: (details) {
              if (details.files.isNotEmpty) {
                controller.selectVideoPath(details.files.first.path);
              }
            },
            child: InkWell(
              onTap: controller.pickVideo,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
              child: Container(
                height: 190,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFF17243A),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                  border: Border.all(color: accentBlue.withAlpha(80)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: accentBlue.withAlpha(30),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.video_file_outlined,
                        color: Color(0xFF93C5FD),
                        size: 27,
                      ),
                    ),
                    const SizedBox(height: 13),
                    Text(
                      path == null ? 'Drop your video here' : p.basename(path),
                      style: Theme.of(context).textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      path == null
                          ? 'or click to browse · MP4, MOV, MKV'
                          : 'Click to choose a different video',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: metadata == null
                ? Row(
                    children: [
                      const Icon(
                        Icons.info_outline,
                        size: 16,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Video details will appear here',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  )
                : Wrap(
                    spacing: 22,
                    runSpacing: 12,
                    children: [
                      _MetadataItem(
                        label: 'DURATION',
                        value: controller.formatDuration(
                          metadata.durationSeconds,
                        ),
                      ),
                      _MetadataItem(
                        label: 'RESOLUTION',
                        value: '${metadata.width} × ${metadata.height}',
                      ),
                      _MetadataItem(
                        label: 'CODEC',
                        value: metadata.codec.toUpperCase(),
                      ),
                      _MetadataItem(
                        label: 'FRAME RATE',
                        value: '${metadata.frameRate.toStringAsFixed(2)} fps',
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _MetadataItem extends StatelessWidget {
  const _MetadataItem({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: Color(0xFF64748B),
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
      const SizedBox(height: 4),
      Text(value, style: Theme.of(context).textTheme.titleMedium),
    ],
  );
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final preset = controller.preset;
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            'Render preset',
            subtitle: 'Tune output quality',
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _DropdownSetting<OutputResolution>(
                  label: 'RESOLUTION',
                  value: preset.resolution,
                  values: OutputResolution.values,
                  display: (value) => switch (value) {
                    OutputResolution.original => 'Original',
                    OutputResolution.p1080 => '1080p',
                    OutputResolution.p720 => '720p',
                  },
                  onChanged: (value) => controller.updatePreset(
                    RenderPreset(
                      resolution: value,
                      codec: preset.codec,
                      crf: preset.crf,
                      threadLimit: preset.threadLimit,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DropdownSetting<OutputCodec>(
                  label: 'CODEC',
                  value: preset.codec,
                  values: OutputCodec.values,
                  display: (value) => value == OutputCodec.h264
                      ? 'H.264 / x264'
                      : 'H.265 / x265',
                  onChanged: (value) => controller.updatePreset(
                    RenderPreset(
                      resolution: preset.resolution,
                      codec: value,
                      crf: preset.crf,
                      threadLimit: preset.threadLimit,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Row(
            children: [
              const Text(
                'CRF QUALITY',
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              Text(
                '${preset.crf} · ${preset.crf <= 20
                    ? 'High'
                    : preset.crf >= 30
                    ? 'Small file'
                    : 'Balanced'}',
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Slider(
            value: preset.crf.toDouble(),
            min: 15,
            max: 35,
            divisions: 20,
            onChanged: (value) => controller.updatePreset(
              RenderPreset(
                resolution: preset.resolution,
                codec: preset.codec,
                crf: value.round(),
                threadLimit: preset.threadLimit,
              ),
            ),
          ),
          const SizedBox(height: 7),
          SizedBox(
            width: double.infinity,
            height: 45,
            child: FilledButton.icon(
              onPressed:
                  controller.isPreparing ||
                      controller.isRenderActive ||
                      !controller.ffmpegAvailable
                  ? null
                  : controller.startRender,
              icon: controller.isPreparing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 19),
              label: Text(
                controller.isPreparing
                    ? '${controller.preparationStage ?? "Preparing"} · ${(controller.preparationProgress * 100).round()}%'
                    : 'Start Distributed Render',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownSetting<T> extends StatelessWidget {
  const _DropdownSetting({
    required this.label,
    required this.value,
    required this.values,
    required this.display,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> values;
  final String Function(T) display;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
      const SizedBox(height: 7),
      DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        items: values
            .map(
              (item) => DropdownMenuItem<T>(
                value: item,
                child: Text(display(item), overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        onChanged: (item) {
          if (item != null) onChanged(item);
        },
      ),
    ],
  );
}

class _MasterConnectionCard extends StatelessWidget {
  const _MasterConnectionCard({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final port = controller.transport?.port;
    final token = controller.transport?.connectionToken;
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accentBlue.withAlpha(25),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.hub_outlined,
                  color: Color(0xFF93C5FD),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invite workers to this render',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      port == null
                          ? 'Start a render to open the access-key protected LAN transfer server.'
                          : 'Enter the Master connection details on each Worker Node.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (port != null && token != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _CopyValue(
                  label: 'MASTER IP',
                  value: controller.profile?.ipAddress ?? '—',
                ),
                _CopyValue(label: 'PORT', value: '$port'),
                _CopyValue(label: 'ACCESS KEY', value: token),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CopyValue extends StatelessWidget {
  const _CopyValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Copy $label',
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: value));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$label copied to clipboard'),
              duration: const Duration(seconds: 1),
            ),
          );
        }
      },
      child: Container(
        constraints: const BoxConstraints(maxWidth: 170),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: appBackground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 9, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 10),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NodesPanel extends StatelessWidget {
  const _NodesPanel({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            'Connected LAN nodes',
            subtitle:
                '${controller.nodes.length} computer${controller.nodes.length == 1 ? '' : 's'} discovered',
            trailing: Row(
              children: [
                const Text(
                  'Use this PC',
                  style: TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                ),
                const SizedBox(width: 7),
                Switch(
                  value: controller.useLocalWorker,
                  onChanged: controller.setUseLocalWorker,
                  activeThumbColor: successGreen,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (controller.nodes.isEmpty)
            Container(
              height: 74,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: appBackground,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                'No workers found yet · Open Worker Node mode on another PC to join',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: controller.nodes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 9),
                itemBuilder: (context, index) =>
                    _NodeCard(node: controller.nodes[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({required this.node});
  final ComputeNode node;

  @override
  Widget build(BuildContext context) {
    final color = switch (node.status) {
      NodeStatus.idle => successGreen,
      NodeStatus.busy => warningAmber,
      NodeStatus.paused => const Color(0xFF64748B),
      NodeStatus.offline => const Color(0xFF64748B),
    };
    return Container(
      width: 245,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: appBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(Icons.computer_rounded, color: color, size: 23),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.hostname,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${node.cpuCores} cores · ${node.ipAddress}',
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
          StatusBadge(label: node.status.name.toUpperCase(), color: color),
        ],
      ),
    );
  }
}

class _ChunksPanel extends StatelessWidget {
  const _ChunksPanel({required this.controller});
  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final job = controller.job;
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            'Live chunk grid',
            subtitle: job == null
                ? 'Your render tasks will appear here'
                : '${controller.completedChunks} / ${controller.totalChunks} chunks complete',
            trailing: job == null ? null : _JobStatus(job: job),
          ),
          if (job != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: job.progress,
                minHeight: 5,
                backgroundColor: borderColor,
                color: successGreen,
              ),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = (constraints.maxWidth / 225)
                    .floor()
                    .clamp(1, 5)
                    .toInt();
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 82,
                  ),
                  itemCount: job.chunks.length,
                  itemBuilder: (context, index) => _ChunkCard(
                    chunk: job.chunks[index],
                    workerName: controller.workerName(
                      job.chunks[index].workerId,
                    ),
                  ),
                );
              },
            ),
          ] else
            Container(
              margin: const EdgeInsets.only(top: 15),
              height: 88,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: appBackground,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                'Start a render to see the chunk queue',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _JobStatus extends StatelessWidget {
  const _JobStatus({required this.job});
  final RenderJob job;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (job.status) {
      RenderJobStatus.preparing => ('PREPARING', warningAmber),
      RenderJobStatus.rendering => ('RENDERING', accentBlue),
      RenderJobStatus.merging => ('MERGING', warningAmber),
      RenderJobStatus.complete => ('COMPLETE', successGreen),
      RenderJobStatus.failed => ('FAILED', const Color(0xFFF87171)),
    };
    return StatusBadge(label: label, color: color);
  }
}

class _ChunkCard extends StatelessWidget {
  const _ChunkCard({required this.chunk, required this.workerName});
  final VideoChunk chunk;
  final String workerName;

  @override
  Widget build(BuildContext context) {
    final (status, color, icon) = switch (chunk.status) {
      ChunkStatus.pending => (
        'PENDING',
        const Color(0xFF64748B),
        Icons.schedule_rounded,
      ),
      ChunkStatus.processing => ('RENDERING', accentBlue, Icons.sync_rounded),
      ChunkStatus.complete => (
        'DONE',
        successGreen,
        Icons.check_circle_outline_rounded,
      ),
      ChunkStatus.failed => (
        'FAILED',
        const Color(0xFFF87171),
        Icons.error_outline_rounded,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: appBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 14),
              const SizedBox(width: 6),
              Text(
                chunk.id,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                status,
                style: TextStyle(
                  fontSize: 9,
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Spacer(),
          if (chunk.status == ChunkStatus.processing) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: chunk.progress,
                minHeight: 4,
                backgroundColor: borderColor,
                color: color,
              ),
            ),
            const SizedBox(height: 5),
          ],
          Text(
            chunk.status == ChunkStatus.processing
                ? workerName
                : '${chunk.durationSeconds.toStringAsFixed(1)} sec',
            style: const TextStyle(fontSize: 9, color: Color(0xFF94A3B8)),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withAlpha(20),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withAlpha(80)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              Text(message, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
}
