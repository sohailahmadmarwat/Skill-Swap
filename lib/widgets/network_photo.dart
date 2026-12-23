import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/cloudinary.dart';

/// A photo from the internet, downloaded only as large as it is shown and kept
/// on the device so it is not downloaded again.
class NetworkPhoto extends StatelessWidget {
  const NetworkPhoto(
    this.url, {
    super.key,
    required this.width,
    required this.height,
    required this.fallback,
    this.loading,
  });

  final String url;
  final double width;
  final double height;

  /// Shown when there is no photo to show.
  final Widget fallback;
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    final shown = width.isFinite ? width : MediaQuery.sizeOf(context).width;
    final pixels = (shown * MediaQuery.devicePixelRatioOf(context)).ceil();
    // Loads the photo and keeps a copy on the device
    return CachedNetworkImage(
      imageUrl: Cloudinary.sized(url, pixels),
      width: width,
      height: height,
      fit: BoxFit.cover,
      // Other sites send their own size, so it is reduced here instead.
      memCacheWidth: kIsWeb ? null : pixels,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => loading ?? fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}
