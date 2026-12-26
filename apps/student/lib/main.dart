import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

import 'app/app.dart';
import 'data/repositories/material_background_download_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Start the native transfer database before the first material download.
  // Initialization is intentionally non-blocking so a plugin/platform issue
  // cannot prevent the application from opening.
  MaterialBackgroundDownloadService.instance.initialize().catchError((error) {
    debugPrint('Background material downloads are unavailable: $error');
  });
  runApp(const TrinexApp());
}
