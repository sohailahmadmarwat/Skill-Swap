import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/firebase_emulators.dart';

/// Keeps photos, videos, voice messages and documents on Cloudinary, because
/// Firebase Storage needs a paid plan. The emulator test still uses Storage.
///
/// The preset is unsigned, so no secret is in the app. The limits of that:
/// anyone who has a file's link can open it, and the app cannot delete files.
class Cloudinary {
  Cloudinary({http.Client Function()? newClient})
    : _newClient = newClient ?? http.Client.new;

  static const enabled = !useFirebaseEmulators;
  static const cloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: 'mvrl3tlt',
  );
  static const uploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
    defaultValue: 'skill-swap-chat',
  );

  final http.Client Function() _newClient;

  /// Cloudinary files audio under "video" and documents under "raw".
  static String resourceType(String contentType) =>
      switch (contentType.split('/').first) {
        'image' => 'image',
        'video' || 'audio' => 'video',
        _ => 'raw',
      };

  /// Without an extension Cloudinary converts the file to another format.
  static const _extensions = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'image/gif': 'gif',
    'video/mp4': 'mp4',
    'video/quicktime': 'mov',
    'video/webm': 'webm',
    'video/3gpp': '3gp',
    'audio/mp4': 'm4a',
    'audio/wav': 'wav',
  };

  /// Documents carry their extension in the stored name, other files do not.
  static String _publicId(String path, String contentType, String fileName) =>
      resourceType(contentType) == 'raw'
      ? '$path.${fileName.split('.').last.toLowerCase()}'
      : path;

  /// Where the file uploaded to [path] can be opened. Documents download under
  /// their own name.
  static String urlFor(String path, String contentType, String fileName) {
    final type = resourceType(contentType);
    final base = 'https://res.cloudinary.com/$cloudName/$type/upload';
    final id = _publicId(path, contentType, fileName);
    if (type == 'raw') {
      final dot = fileName.lastIndexOf('.');
      final title = (dot < 0 ? fileName : fileName.substring(0, dot))
          .replaceAll(RegExp('[^A-Za-z0-9 _-]'), '')
          .trim();
      final name = Uri.encodeComponent(title.isEmpty ? 'file' : title);
      return '$base/fl_attachment:$name/$id';
    }
    final extension = _extensions[contentType];
    return extension == null ? '$base/$id' : '$base/$id.$extension';
  }

  /// The same photo no wider than [pixels] and in the smallest format the
  /// device understands. Addresses from other sites stay as they are.
  static String sized(String url, int pixels) {
    const marker = '/image/upload/';
    if (!url.startsWith('https://res.cloudinary.com/') ||
        !url.contains(marker)) {
      return url;
    }
    // A few fixed sizes, so every screen shares the same stored copies.
    const sizes = [128, 256, 512, 1024, 1600];
    final width = sizes.firstWhere(
      (size) => size >= pixels,
      orElse: () => sizes.last,
    );
    return url.replaceFirst(marker, '${marker}c_limit,w_$width/f_auto,q_auto/');
  }

  /// [path] decides the address of the file, see [urlFor].
  CloudinaryUpload upload({
    required String path,
    required String contentType,
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) {
    final publicId = _publicId(path, contentType, fileName);
    final client = _newClient();
    final progress = StreamController<double>.broadcast();
    var canceled = false;

    Future<String> send() async {
      try {
        final request =
            _ProgressRequest(
                Uri.parse(
                  'https://api.cloudinary.com/v1_1/$cloudName'
                  '/${resourceType(contentType)}/upload',
                ),
                (value) {
                  if (!progress.isClosed) progress.add(value);
                },
              )
              ..fields['upload_preset'] = uploadPreset
              ..fields['public_id'] = publicId
              ..files.add(
                filePath == null
                    ? http.MultipartFile.fromBytes(
                        'file',
                        bytes!,
                        filename: fileName,
                      )
                    : await http.MultipartFile.fromPath(
                        'file',
                        filePath,
                        filename: fileName,
                      ),
              );
        final response = await http.Response.fromStream(
          await client.send(request),
        );
        final body = response.body.startsWith('{')
            ? jsonDecode(response.body) as Map<String, dynamic>
            : const <String, dynamic>{};
        final url = body['secure_url'];
        if (response.statusCode == 200 &&
            url is String &&
            body['public_id'] == publicId) {
          return url;
        }
        debugPrint('Cloudinary refused the file: ${response.body}');
        throw _failure('bucket-not-found');
      } on http.ClientException catch (error) {
        debugPrint('Cloudinary upload stopped: $error');
        throw _failure(canceled ? 'canceled' : 'unavailable');
      } finally {
        client.close();
        unawaited(progress.close());
      }
    }

    return CloudinaryUpload(
      progress: progress.stream,
      url: send(),
      cancel: () async {
        canceled = true;
        client.close();
      },
    );
  }

  Future<Uint8List> read(String url) async {
    final client = _newClient();
    try {
      final response = await client.get(Uri.parse(url));
      if (response.statusCode != 200) throw _failure('object-not-found');
      return response.bodyBytes;
    } finally {
      client.close();
    }
  }

  /// The screens already explain Firebase error codes, so reuse them.
  static FirebaseException _failure(String code) =>
      FirebaseException(plugin: 'cloudinary', code: code);
}

class CloudinaryUpload {
  const CloudinaryUpload({
    required this.progress,
    required this.url,
    required this.cancel,
  });

  /// From 0 to 1.
  final Stream<double> progress;
  final Future<String> url;
  final Future<void> Function() cancel;
}

class _ProgressRequest extends http.MultipartRequest {
  _ProgressRequest(Uri url, this.onProgress) : super('POST', url);

  final void Function(double) onProgress;

  @override
  http.ByteStream finalize() {
    final total = contentLength;
    var sent = 0;
    return http.ByteStream(
      super.finalize().map((chunk) {
        sent += chunk.length;
        onProgress(sent / total);
        return chunk;
      }),
    );
  }
}
