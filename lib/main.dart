import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'features/master_render/master_render_controller.dart';
import 'shared/ngrid_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => MasterRenderController()..initialize(),
      child: const NgridApp(),
    ),
  );
}
