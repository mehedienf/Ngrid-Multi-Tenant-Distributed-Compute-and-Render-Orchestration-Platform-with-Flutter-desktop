import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../features/master_render/master_render_controller.dart';
import '../features/master_render/presentation/master_studio_screen.dart';
import '../features/worker_node/presentation/worker_node_screen.dart';

const Color appBackground = Color(0xFF0F172A);
const Color cardBackground = Color(0xFF1E293B);
const Color accentBlue = Color(0xFF3B82F6);
const Color successGreen = Color(0xFF10B981);
const Color warningAmber = Color(0xFFF59E0B);
const Color borderColor = Color(0xFF334155);

class NgridApp extends StatelessWidget {
  const NgridApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ngrid',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: appBackground,
        colorScheme: const ColorScheme.dark(
          primary: accentBlue,
          secondary: successGreen,
          surface: cardBackground,
          error: Color(0xFFEF4444),
        ),
        textTheme: const TextTheme(
          headlineSmall: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          titleMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          bodyMedium: TextStyle(fontSize: 13, color: Color(0xFFCBD5E1)),
          bodySmall: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
        ),
        sliderTheme: const SliderThemeData(
          activeTrackColor: accentBlue,
          thumbColor: Colors.white,
          inactiveTrackColor: borderColor,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: appBackground,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
        ),
        cardTheme: CardThemeData(
          color: cardBackground,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: borderColor),
          ),
        ),
        useMaterial3: true,
      ),
      home: const NgridShell(),
    );
  }
}

class NgridShell extends StatelessWidget {
  const NgridShell({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<MasterRenderController>(
      builder: (context, controller, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(controller: controller),
              Expanded(
                child: controller.isMasterMode
                    ? const MasterStudioScreen()
                    : const WorkerNodeScreen(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final MasterRenderController controller;

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final localActive = controller.isMasterMode
        ? controller.useLocalWorker
        : controller.worker?.enabled == true;
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: Color(0xFF111C30),
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          const Text(
            'ngrid',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF1D4ED8).withAlpha(50),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: accentBlue.withAlpha(100)),
            ),
            child: const Text(
              'LAN MVP',
              style: TextStyle(
                color: Color(0xFF93C5FD),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const Spacer(),
          _ModeToggle(
            isMasterMode: controller.isMasterMode,
            onChanged: controller.setMode,
          ),
          const Spacer(),
          if (controller.isInitializing)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: profile == null
                    ? warningAmber
                    : localActive
                    ? successGreen
                    : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              profile == null
                  ? 'Starting…'
                  : '${profile.hostname} · ${localActive ? 'ACTIVE' : 'PAUSED'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.isMasterMode, required this.onChanged});

  final bool isMasterMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: appBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeButton(
            label: 'Master Studio',
            icon: Icons.dashboard_outlined,
            selected: isMasterMode,
            onTap: () => onChanged(true),
          ),
          _ModeButton(
            label: 'Worker Node',
            icon: Icons.memory_rounded,
            selected: !isMasterMode,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? cardBackground : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: selected ? Colors.white : Colors.grey),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? Colors.white : Colors.grey,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
