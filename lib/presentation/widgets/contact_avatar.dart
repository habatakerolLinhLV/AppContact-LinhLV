import 'package:flutter/material.dart';

import '../../domain/models/contact_model.dart';

/// Ultra-lightweight Apple gradient avatar: zero BoxShadow/Clip saveLayer overhead in lists.
class ContactAvatar extends StatelessWidget {
  const ContactAvatar({
    super.key,
    required this.contact,
    this.radius = 20,
    this.enableHero = false,
    this.showShadow = false,
  });

  final AppContact contact;
  final double radius;
  final bool enableHero;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final photoUrl = contact.photoUrl;
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;

    final Widget core = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: contact.avatarGradient,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: contact.avatarColor.withValues(alpha: 0.22),
                  blurRadius: radius * 0.4,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: hasPhoto
            ? ClipOval(
                child: Image.network(
                  photoUrl,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  cacheWidth: (size * 2).round(),
                  errorBuilder: (_, _, _) => _buildInitials(),
                ),
              )
            : _buildInitials(),
      ),
    );

    if (!enableHero) return core;
    return Hero(
      tag: 'contact_avatar_${contact.id}',
      child: Material(type: MaterialType.transparency, child: core),
    );
  }

  Widget _buildInitials() {
    return Center(
      child: Text(
        contact.initials,
        // Initials sit in a fixed-size circle.
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 0.68,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}
