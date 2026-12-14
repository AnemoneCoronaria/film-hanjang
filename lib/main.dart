import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      // 색을 빼고 흑백 위주로: 사진이 돋보이게.
      theme: ThemeData(
        colorScheme: .fromSeed(
          seedColor: const Color(0xFF8E8E93),
          brightness: .dark,
          dynamicSchemeVariant: .monochrome,
        ),
        scaffoldBackgroundColor: Colors.black,
        snackBarTheme: const SnackBarThemeData(behavior: .floating),
      ),
      home: const CameraScreen(),
    );
  }
}
