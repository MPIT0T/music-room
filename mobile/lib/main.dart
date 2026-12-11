import 'package:music_room/core/services.dart';
import 'package:music_room/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_room/app/router.dart';
import 'package:music_room/app/messenger.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The API address chosen in the app must be known before the first request
  await serverSettings.load();
  apiClient.onSessionExpired = () {
    AppRouterConfig.router.go('/welcome');
    realtimeService.disconnect();
    showAppMessage('You have been signed out. Please log in again.');
  };
  runApp(
    MaterialApp.router(
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      routerConfig: AppRouterConfig.router,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
    ),
  );
}
