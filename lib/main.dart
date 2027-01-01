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
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'AppContact',
          debugShowCheckedModeBanner: false,
          themeMode: _controller.themeMode,
          theme: AppleTheme.light(),
          darkTheme: AppleTheme.dark(),
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
