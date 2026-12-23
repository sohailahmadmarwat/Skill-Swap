import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import '../services/firebase_storage_service.dart';
import '../theme/colors.dart';
import 'network_photo.dart';

/// The round profile photo. Without a photo it shows the first letter of the
/// name.
class UserAvatar extends StatefulWidget {
  final String name;
  final String? image;
  final double radius;
  final VoidCallback? onTap;

  const UserAvatar({
    super.key,
    required this.name,
    this.image,
    this.radius = 24,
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

  /// The first letter, shown when there is no photo.
  Widget _initial(String initial) {
    return Text(
      initial,
      style: TextStyle(
        color: AppColors.onPrimary,
        fontSize: widget.radius * 0.9,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.5,
      ),
    );
  }

  /// Picks how to show the photo: from storage, from the web or from the app.
  Widget _imageWidget(String? image, String initial) {
    if (image == null || image.isEmpty) return _initial(initial);
    if (image.startsWith('profile_photos/')) {
      // Older photo in Firebase Storage
      return FutureBuilder<Uint8List?>(
        future: _storageImage,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return _initial(initial);
          // The photo, cut into a circle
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

    final size = widget.radius * 2;
    // Photo from the web, or one that is part of the app
    return ClipOval(
      child: image.startsWith('http')
          ? NetworkPhoto(
              image,
              width: size,
              height: size,
              fallback: Center(child: _initial(initial)),
            )
          : Image.asset(
              image,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _initial(initial),
            ),
    );
  }

  /// Draws the circle and makes it tappable when [UserAvatar.onTap] is set.
  @override
  Widget build(BuildContext context) {
    final image = widget.image?.trim();
    final initial = _getFirstLetter(widget.name);

    // Border around the photo
    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
      // The circle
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
    // Not tappable: only described for screen readers
    return Semantics(
      image: true,
      label: description,
      excludeSemantics: true,
      child: avatar,
    );
  }
}
