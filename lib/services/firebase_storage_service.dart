import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import 'cloudinary.dart';

class FirebaseStorageService {
  FirebaseStorageService({FirebaseStorage? storage, FirebaseAuth? auth})
    : _storage = storage ?? FirebaseStorage.instance,
      _auth = auth ?? FirebaseAuth.instance;

  static const int maxProfilePhotoBytes = 5 * 1024 * 1024;
  static bool get supportsCurrentPlatform =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  Future<String> uploadProfilePhoto(String uid, XFile file) =>
      _uploadProfileImage(uid, file, objectName: 'avatar');

  Future<String> uploadCoverPhoto(String uid, XFile file) =>
      _uploadProfileImage(uid, file, objectName: 'cover');

  /// Deletes the avatar and cover photo; photos that do not exist are skipped.
  ///
  /// Only for Firebase Storage. The app has no right to delete files from
  /// Cloudinary, and the links disappear together with the profile.
  Future<void> deleteProfileImages(String uid) async {
    if (Cloudinary.enabled) return;
    for (final name in const ['avatar', 'cover']) {
      try {
        await _storage.ref('profile_photos/$uid/$name').delete();
      } on FirebaseException catch (error) {
        if (error.code != 'object-not-found') rethrow;
      }
    }
  }

  Future<String> _uploadProfileImage(
    String uid,
    XFile file, {
    required String objectName,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid || !user.emailVerified) {
      throw StateError(
        'A verified account is required to upload a profile photo.',
      );
    }
    if (!supportsCurrentPlatform) {
      throw UnsupportedError(
        'Profile photo uploads are supported on Android, iOS, macOS, and web.',
      );
    }
    if (uid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'Must not be empty.');
    }
    final size = await file.length();
    if (size == 0 || size > maxProfilePhotoBytes) {
      throw const FormatException('Choose an image no larger than 5 MiB.');
    }

    final bytes = await file.readAsBytes();
    if (Cloudinary.enabled) {
      // A new name each time: an unsigned upload cannot replace a file.
      final version = DateTime.now().millisecondsSinceEpoch;
      return Cloudinary()
          .upload(
            path: 'profile_photos/$uid/${objectName}_$version',
            contentType: _contentType(file),
            fileName: file.name,
            bytes: bytes,
          )
          .url;
    }
    final reference = _storage.ref('profile_photos/$uid/$objectName');
    await reference.putData(
      bytes,
      SettableMetadata(contentType: _contentType(file)),
    );
    return reference.fullPath;
  }

  String _contentType(XFile file) {
    final mimeType = file.mimeType;
    if (mimeType != null && mimeType.startsWith('image/')) return mimeType;

    final extension = file.name.split('.').last.toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'image/jpeg',
    };
  }
}
