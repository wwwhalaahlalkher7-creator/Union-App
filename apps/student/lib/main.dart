import 'shared/widgets/app_sounds.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSounds.load().catchError((_) {});
  runApp(const TrinexApp());
}
