import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import '../services/firebase_storage_service.dart';
import '../theme/colors.dart';

class ProfileCover extends StatefulWidget {
  const ProfileCover({
    super.key,
    this.coverPhoto,
    this.height = 180,
    this.borderRadius,
    this.child,
  });

  final String? coverPhoto;
  final double height;
  final BorderRadius? borderRadius;
  final Widget? child;

  @override
  State<ProfileCover> createState() => _ProfileCoverState();
}

class _ProfileCoverState extends State<ProfileCover> {
  Future<Uint8List?>? _storageImage;

  @override
  void initState() {
    super.initState();
    _prepareStorageImage();
  }

  @override
  void didUpdateWidget(covariant ProfileCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverPhoto != widget.coverPhoto) {
      _prepareStorageImage();
    }
  }

  void _prepareStorageImage() {
    final path = widget.coverPhoto?.trim();
    if (path == null || !path.startsWith('profile_photos/')) {
      _storageImage = null;
      return;
    }

    if (!FirebaseStorageService.supportsCurrentPlatform ||
        Firebase.apps.isEmpty) {
      _storageImage = Future<Uint8List?>.value(null);
      return;
    }

    _storageImage = Future<Uint8List?>.sync(
      () => FirebaseStorage.instance.ref(path).getData(5 * 1024 * 1024),
    );
  }

  Widget _defaultCover() => Image.asset(
    'assets/images/cover.jpg',
    width: double.infinity,
    height: widget.height,
    fit: BoxFit.cover,
  );

  Widget _backgroundImage() {
    final cover = widget.coverPhoto?.trim();
    if (cover == null || cover.isEmpty) return _defaultCover();

    if (cover.startsWith('profile_photos/')) {
      return FutureBuilder<Uint8List?>(
        future: _storageImage,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return _defaultCover();
          return Image.memory(
            bytes,
            width: double.infinity,
            height: widget.height,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _defaultCover(),
          );
        },
      );
    }

    final uri = Uri.tryParse(cover);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return Image.network(
        cover,
        width: double.infinity,
        height: widget.height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _defaultCover(),
      );
    }

    return _defaultCover();
  }

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _backgroundImage(),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withValues(alpha: 0.2),
                  AppColors.background.withValues(alpha: 0.72),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          if (widget.child != null) widget.child!,
        ],
      ),
    );

    if (widget.borderRadius != null) {
      return ClipRRect(borderRadius: widget.borderRadius!, child: content);
    }
    return content;
  }
}
