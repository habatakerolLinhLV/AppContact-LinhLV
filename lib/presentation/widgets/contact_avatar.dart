import 'package:flutter/material.dart';

import '../../domain/models/contact_model.dart';

/// Apple-style gradient avatar with real photo support and smooth Hero transition.
class ContactAvatar extends StatelessWidget {
  const ContactAvatar({
    super.key,
    required this.contact,
    this.radius = 20,
    this.enableHero = true,
  });

  final AppContact contact;
  final double radius;
  final bool enableHero;

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final photoUrl = contact.photoUrl;

    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: contact.avatarGradient,
        boxShadow: [
          BoxShadow(
            color: contact.avatarColor.withValues(alpha: 0.25),
            blurRadius: radius * 0.45,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: photoUrl != null && photoUrl.isNotEmpty
          ? Image.network(
              photoUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 2).round(),
              errorBuilder: (_, _, _) => _buildInitials(),
            )
          : _buildInitials(),
    );

    if (!enableHero) return avatar;
    return Hero(
      tag: 'contact_avatar_${contact.id}',
      child: Material(type: MaterialType.transparency, child: avatar),
    );
  }

  Widget _buildInitials() {
    return Center(
      child: Text(
        contact.initials,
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
