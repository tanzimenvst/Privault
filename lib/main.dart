import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/state/vault_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = VaultController.createDefault();
  await controller.initialize();
  runApp(PrivaultApp(controller: controller));
}
