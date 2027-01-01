import 'package:flutter/material.dart';

import 'core/theme/apple_theme.dart';
import 'presentation/controllers/contact_controller.dart';
import 'presentation/screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AppContactApp());
}

class AppContactApp extends StatefulWidget {
  const AppContactApp({super.key});

  @override
  State<AppContactApp> createState() => _AppContactAppState();
}

class _AppContactAppState extends State<AppContactApp> {
  final ContactController _controller = ContactController();
  late final ThemeData _light = AppleTheme.light();
  late final ThemeData _dark = AppleTheme.dark();

  @override
  void initState() {
    super.initState();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _controller.themeModeListenable,
      // HomeScreen listens to the controller itself.
      child: HomeScreen(controller: _controller),
      builder: (context, themeMode, home) {
        return MaterialApp(
          title: 'AppContact',
          debugShowCheckedModeBanner: false,
          themeMode: themeMode,
          theme: _light,
          darkTheme: _dark,
          builder: (context, child) {
            return ValueListenableBuilder<double>(
              valueListenable: _controller.fontScaleListenable,
              child: child,
              builder: (context, scale, inner) {
                final mq = MediaQuery.of(context);
                final effectiveScale = mq.textScaler.scale(1.0) * scale;
                return MediaQuery(
                  data: mq.copyWith(
                    textScaler: TextScaler.linear(effectiveScale.clamp(0.8, 2.2)),
                  ),
                  child: inner!,
                );
              },
            );
          },
          home: home,
        );
      },
    );
  }
}
