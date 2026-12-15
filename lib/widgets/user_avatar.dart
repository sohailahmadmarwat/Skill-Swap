import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import '../services/firebase_storage_service.dart';
import '../theme/colors.dart';

class UserAvatar extends StatefulWidget {
  final String name;
  final String? image;
  final double radius;
  final bool showGlow;
  final VoidCallback? onTap;

  const UserAvatar({
    super.key,
    required this.name,
    this.image,
    this.radius = 24,
    this.showGlow = false,
    this.onTap,
  });

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  Future<Uint8List?>? _storageImage;

  @override
  void initState() {
    super.initState();
    _prepareStorageImage();
  }

  @override
  void didUpdateWidget(covariant UserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _prepareStorageImage();
  }

  void _prepareStorageImage() {
    final path = widget.image?.trim();
    if (path == null || !path.startsWith('profile_photos/')) {
      _storageImage = null;
      return;
    }

    if (!FirebaseStorageService.supportsCurrentPlatform) {
      _storageImage = Future<Uint8List?>.value(null);
      return;
    }

    _storageImage = Future<Uint8List?>.sync(
      () => FirebaseStorage.instance.ref(path).getData(5 * 1024 * 1024),
    );
  }

  String _getFirstLetter(String value) {
    final clean = value.trim();
    return clean.isNotEmpty ? clean[0].toUpperCase() : '?';
  }

  ImageProvider<Object> _imageProvider(String path) {
    final uri = Uri.tryParse(path);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return NetworkImage(path);
    }
    return AssetImage(path);
  }

  Widget _initial(String initial) {
    return Text(
      initial,
      style: TextStyle(
        color: Colors.white,
        fontSize: widget.radius * 0.9,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _imageWidget(String? image, String initial) {
    if (image == null || image.isEmpty) return _initial(initial);
    if (image.startsWith('profile_photos/')) {
      return FutureBuilder<Uint8List?>(
        future: _storageImage,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return _initial(initial);
          return ClipOval(
            child: Image.memory(
              bytes,
              width: widget.radius * 2,
              height: widget.radius * 2,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => _initial(initial),
            ),
          );
        },
      );
    }

    return ClipOval(
      child: Image(
        image: _imageProvider(image),
        width: widget.radius * 2,
        height: widget.radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _initial(initial),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image?.trim();
    final initial = _getFirstLetter(widget.name);

    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: widget.showGlow
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.6),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ]
            : null,
        border: Border.all(
          color: widget.showGlow ? AppColors.accentCyan : AppColors.cardBorder,
          width: widget.showGlow ? 2.0 : 1.2,
        ),
      ),
      child: CircleAvatar(
        radius: widget.radius,
        backgroundColor: AppColors.primary,
        child: _imageWidget(image, initial),
      ),
    );

    final description = widget.name.trim().isEmpty
        ? 'Profile picture'
        : 'Profile picture of ${widget.name.trim()}';
    if (widget.onTap != null) {
      // Tappable avatars get a 48x48 dp target and are announced as buttons.
      return Semantics(
        button: true,
        label: description,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(widthFactor: 1, heightFactor: 1, child: avatar),
          ),
        ),
      );
    }
    return Semantics(
      image: true,
      label: description,
      excludeSemantics: true,
      child: avatar,
    );
  }
}
