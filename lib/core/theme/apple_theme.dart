import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class ApplePalette {
  final Color background;
  final Color window;
  final Color sidebar;
  final Color card;
  final Color elevated;
  final Color border;
  final Color text;
  final Color muted;
  final Color blue;
  final Color blueSoft;
  final Color green;
  final Color red;
  final Color inputFill;

  const ApplePalette({
    required this.background,
    required this.window,
    required this.sidebar,
    required this.card,
    required this.elevated,
    required this.border,
    required this.text,
    required this.muted,
    required this.blue,
    required this.blueSoft,
    required this.green,
    required this.red,
    required this.inputFill,
  });

  static const light = ApplePalette(
    background: Color(0xFFF2F2F7),
    window: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF5F5F7),
    card: Color(0xFFFFFFFF),
    elevated: Color(0xFFEFEFF4),
    border: Color(0x243C3C43),
    text: Color(0xFF1C1C1E),
    muted: Color(0xFF6C6C70),
    blue: Color(0xFF007AFF),
    blueSoft: Color(0x1F007AFF),
    green: Color(0xFF34C759),
    red: Color(0xFFFF3B30),
    inputFill: Color(0x1F767680),
  );

  static const dark = ApplePalette(
    background: Color(0xFF000000),
    window: Color(0xFF1C1C1E),
    sidebar: Color(0xFF252528),
    card: Color(0xFF1C1C1E),
    elevated: Color(0xFF2C2C2E),
    border: Color(0x1FFFFFFF),
    text: Color(0xFFF2F2F7),
    muted: Color(0xFF98989D),
    blue: Color(0xFF0A84FF),
    blueSoft: Color(0x380A84FF),
    green: Color(0xFF30D158),
    red: Color(0xFFFF453A),
    inputFill: Color(0x47767680),
  );

  static ApplePalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

class AppleTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: ApplePalette.light.background,
      colorScheme: ColorScheme.light(
        primary: ApplePalette.light.blue,
        surface: ApplePalette.light.card,
        onSurface: ApplePalette.light.text,
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        brightness: Brightness.light,
        primaryColor: Color(0xFF007AFF),
      ),
      dividerColor: ApplePalette.light.border,
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ApplePalette.dark.background,
      colorScheme: ColorScheme.dark(
        primary: ApplePalette.dark.blue,
        surface: ApplePalette.dark.card,
        onSurface: ApplePalette.dark.text,
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: Color(0xFF0A84FF),
      ),
      dividerColor: ApplePalette.dark.border,
    );
  }
}
