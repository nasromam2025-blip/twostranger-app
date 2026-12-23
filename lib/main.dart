import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'screens/home_webview_screen.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const TwoStrangerApp());
}

class TwoStrangerApp extends StatelessWidget {
  const TwoStrangerApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E8A7D);
    return MaterialApp(
      title: 'TwoStranger',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeWebViewScreen(),
    );
  }
}
