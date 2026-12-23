import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'app/komekci_app.dart';
import 'core/localization/language_provider.dart';
import 'core/network/trusted_roots.dart';

export 'app/komekci_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  trustBundledRoots();
  // Keep the screen on while the app is open; the system lifts this by
  // itself when the app goes to the background.
  WakelockPlus.enable().catchError((Object _) {});
  final language = await LanguageProvider.loadSavedLanguage();
  runApp(KomekciApp(initialLanguage: language));
}
