import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/cache/avatar_cache_service.dart';
import '../../domain/models/contact_model.dart';

/// Ultra-lightweight Apple gradient avatar: zero BoxShadow/Clip saveLayer
/// overhead in lists, with disk-backed offline avatar caching.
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
                child: _CachedPhotoImage(
                  url: photoUrl,
                  size: size,
                  fallback: _buildInitials(),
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

class _CachedPhotoImage extends StatefulWidget {
  const _CachedPhotoImage({
    required this.url,
    required this.size,
    required this.fallback,
  });

  final String url;
  final double size;
  final Widget fallback;

  @override
  State<_CachedPhotoImage> createState() => _CachedPhotoImageState();
}

class _CachedPhotoImageState extends State<_CachedPhotoImage> {
  File? _cachedFile;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _CachedPhotoImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _cachedFile = null;
      _resolve();
    }
  }

  void _resolve() {
    final syncFile = AvatarCacheService.instance.getCachedFileSync(widget.url);
    if (syncFile != null) {
      _cachedFile = syncFile;
      return;
    }
    AvatarCacheService.instance.fetchAndCache(widget.url).then((file) {
      if (mounted && file != null) {
        setState(() => _cachedFile = file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cachePx = (widget.size * 2).round();
    final file = _cachedFile;
    if (file != null) {
      return Image.file(
        file,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: cachePx,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    return Image.network(
      widget.url,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      cacheWidth: cachePx,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}
