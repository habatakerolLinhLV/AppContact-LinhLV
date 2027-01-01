import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Signature Zalo speech-bubble icon with crisp "Zalo" wordmark inside.
class ZaloSignatureIcon extends StatelessWidget {
  const ZaloSignatureIcon({
    super.key,
    this.size = 18,
    this.color = const Color(0xFF0068FF),
    this.textColor = Colors.white,
  });

  final double size;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _SpeechBubblePainter(color: color),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: size * 0.08),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Zalo',
                style: TextStyle(
                  color: textColor,
                  fontSize: size * 0.34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Signature WhatsApp icon: speech bubble ring with telephone handset inside.
class WhatsAppSignatureIcon extends StatelessWidget {
  const WhatsAppSignatureIcon({
    super.key,
    this.size = 18,
    this.color = const Color(0xFF15803D),
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _WhatsAppRingPainter(color: color),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: size * 0.04, left: size * 0.03),
            child: Icon(
              CupertinoIcons.phone_fill,
              size: size * 0.48,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeechBubblePainter extends CustomPainter {
  const _SpeechBubblePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final w = size.width;
    final h = size.height;
    final ovalRect = Rect.fromLTWH(w * 0.04, h * 0.06, w * 0.92, h * 0.78);
    canvas.drawOval(ovalRect, paint);

    // Classic bottom-left speech tail
    final tail = Path()
      ..moveTo(w * 0.22, h * 0.68)
      ..lineTo(w * 0.10, h * 0.94)
      ..lineTo(w * 0.42, h * 0.78)
      ..close();
    canvas.drawPath(tail, paint);
  }

  @override
  bool shouldRepaint(covariant _SpeechBubblePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WhatsAppRingPainter extends CustomPainter {
  const _WhatsAppRingPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.width * 0.105;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final cx = size.width * 0.52;
    final cy = size.height * 0.47;
    final r = size.width * 0.40;

    // Open arc leaving room for bottom-left speech tail
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: r),
      math.pi * 0.86,
      math.pi * 1.74,
      false,
      paint,
    );

    // Bottom-left WhatsApp tail
    final tail = Path()
      ..moveTo(cx - r * 0.88, cy + r * 0.44)
      ..lineTo(size.width * 0.08, size.height * 0.92)
      ..lineTo(cx - r * 0.42, cy + r * 0.88);
    canvas.drawPath(tail, paint);
  }

  @override
  bool shouldRepaint(covariant _WhatsAppRingPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Three refined Apple iOS 18 tinted translucent quick-action pills:
/// Phone · Zalo · WhatsApp.
class AppleQuickOttBar extends StatelessWidget {
  const AppleQuickOttBar({
    super.key,
    required this.onCall,
    required this.onZalo,
    required this.onWhatsApp,
    this.onSelectedBlueBackground = false,
  });

  final VoidCallback onCall;
  final VoidCallback onZalo;
  final VoidCallback onWhatsApp;
  final bool onSelectedBlueBackground;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final callBg = onSelectedBlueBackground
        ? Colors.white.withValues(alpha: 0.22)
        : (isDark
            ? const Color(0xFF0A84FF).withValues(alpha: 0.18)
            : const Color(0xFF007AFF).withValues(alpha: 0.10));
    final callFg = onSelectedBlueBackground
        ? Colors.white
        : (isDark ? const Color(0xFF409CFF) : const Color(0xFF007AFF));

    final zaloBg = onSelectedBlueBackground
        ? Colors.white.withValues(alpha: 0.22)
        : (isDark
            ? const Color(0xFF0068FF).withValues(alpha: 0.22)
            : const Color(0xFF0068FF).withValues(alpha: 0.11));
    final zaloFg = onSelectedBlueBackground
        ? Colors.white
        : (isDark ? const Color(0xFF4DA3FF) : const Color(0xFF0068FF));
    final zaloText = onSelectedBlueBackground
        ? const Color(0xFF007AFF)
        : Colors.white;

    final waBg = onSelectedBlueBackground
        ? Colors.white.withValues(alpha: 0.22)
        : (isDark
            ? const Color(0xFF25D366).withValues(alpha: 0.20)
            : const Color(0xFF25D366).withValues(alpha: 0.13));
    final waFg = onSelectedBlueBackground
        ? Colors.white
        : (isDark ? const Color(0xFF30D158) : const Color(0xFF15803D));

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _QuickPill(
          tooltip: 'Gọi điện thoại mặc định',
          bg: callBg,
          onTap: onCall,
          child: Icon(CupertinoIcons.phone_fill, size: 14, color: callFg),
        ),
        const SizedBox(width: 6),
        _QuickPill(
          tooltip: 'Mở Zalo',
          bg: zaloBg,
          onTap: onZalo,
          child: ZaloSignatureIcon(
            size: 18,
            color: zaloFg,
            textColor: zaloText,
          ),
        ),
        const SizedBox(width: 6),
        _QuickPill(
          tooltip: 'Mở WhatsApp',
          bg: waBg,
          onTap: onWhatsApp,
          child: WhatsAppSignatureIcon(size: 18, color: waFg),
        ),
      ],
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.tooltip,
    required this.bg,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final Color bg;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
