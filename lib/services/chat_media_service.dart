import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../models/chat_attachment.dart';
import 'cloudinary.dart';

/// Something the user chose to send, before it is uploaded.
class OutgoingMedia {
  const OutgoingMedia({
    required this.kind,
    required this.name,
    required this.contentType,
    required this.bytes,
    this.duration,
  }) : filePath = null,
       _fileSize = null;

  /// Sent straight from the device, so a large video is never held in memory.
  OutgoingMedia.fromFile({
    required this.kind,
    required this.name,
    required this.contentType,
    required String this.filePath,
    required int size,
    this.duration,
  }) : bytes = Uint8List(0),
       _fileSize = size;

  final AttachmentKind kind;
  final String name;
  final String contentType;
  final Uint8List bytes;
  final Duration? duration;
  final String? filePath;
  final int? _fileSize;

  int get size => _fileSize ?? bytes.length;

  OutgoingMedia withDuration(Duration? value) => filePath == null
      ? OutgoingMedia(
          kind: kind,
          name: name,
          contentType: contentType,
          bytes: bytes,
          duration: value,
        )
      : OutgoingMedia.fromFile(
          kind: kind,
          name: name,
          contentType: contentType,
          filePath: filePath!,
          size: size,
          duration: value,
        );

  /// Null when the file can be sent, otherwise what to do about it.
  String? get problem {
    if (size == 0) return 'That file is empty. Choose another one.';
    final limit = ChatAttachment.maxBytesFor(kind);
    if (size > limit) {
      final what = kind == AttachmentKind.video ? 'video' : 'file';
      return 'That $what is ${formatBytes(size)}. The limit is '
          '${formatBytes(limit)}. Send a '
          '${kind == AttachmentKind.video ? 'shorter' : 'smaller'} $what or '
          'share a link.';
    }
    return null;
  }
}

class ChatUpload {
  const ChatUpload({
    required this.progress,
    required this.done,
    required this.cancel,
  });

  /// From 0 to 1.
  final Stream<double> progress;
  final Future<ChatAttachment> done;
  final Future<void> Function() cancel;
}

class ChatMediaService {
  ChatMediaService({
    FirebaseStorage? storage,
    FirebaseAuth? auth,
    Cloudinary? cloudinary,
  }) : _storageOverride = storage,
       _authOverride = auth,
       _cloudinary = cloudinary ?? Cloudinary();

  final FirebaseStorage? _storageOverride;
  final FirebaseAuth? _authOverride;
  final Cloudinary _cloudinary;

  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static final Map<String, Future<Uint8List?>> _images = {};
  static final Map<String, Future<String>> _urls = {};

  ChatUpload upload({
    required String requestId,
    required String messageId,
    required OutgoingMedia media,
  }) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in to send files.');
    final problem = media.problem;
    if (problem != null) throw StateError(problem);

    final name = safeFileName(media.name);
    final path = ChatAttachment.pathFor(
      requestId: requestId,
      senderUid: uid,
      messageId: messageId,
    );
    final attachment = ChatAttachment(
      kind: media.kind,
      path: path,
      name: name,
      contentType: media.contentType,
      size: media.size,
      duration: media.duration,
    );
    if (Cloudinary.enabled) {
      final upload = _cloudinary.upload(
        path: path,
        contentType: media.contentType,
        fileName: name,
        bytes: media.bytes,
        filePath: media.filePath,
      );
      return ChatUpload(
        progress: upload.progress,
        done: upload.url.then((_) => attachment),
        cancel: upload.cancel,
      );
    }
    final ref = _storage.ref(path);
    final metadata = SettableMetadata(
      contentType: media.contentType,
      // Documents download under their own name instead of opening as a page.
      contentDisposition: media.kind == AttachmentKind.file
          ? "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}"
          : 'inline',
    );
    final filePath = media.filePath;
    final task = filePath == null
        ? ref.putData(media.bytes, metadata)
        : ref.putFile(File(filePath), metadata);
    return ChatUpload(
      progress: task.snapshotEvents
          .where((event) => event.totalBytes > 0)
          .map((event) => event.bytesTransferred / event.totalBytes),
      done: task.then((_) => attachment),
      cancel: () async {
        await task.cancel();
      },
    );
  }

  /// Where a photo can be shown from at a smaller size, or null in the
  /// emulator, which has no such service.
  String? photoUrl(ChatAttachment attachment) => Cloudinary.enabled
      ? Cloudinary.urlFor(
          attachment.path,
          attachment.contentType,
          attachment.name,
        )
      : null;

  Future<Uint8List?> imageBytes(ChatAttachment attachment) =>
      _cached(_images, attachment.path, () {
        if (Cloudinary.enabled) {
          return _cloudinary.read(
            Cloudinary.urlFor(
              attachment.path,
              attachment.contentType,
              attachment.name,
            ),
          );
        }
        return _storage.ref(attachment.path).getData(ChatAttachment.maxBytes);
      });

  Future<String> downloadUrl(ChatAttachment attachment) =>
      _cached(_urls, attachment.path, () async {
        if (Cloudinary.enabled) {
          return Cloudinary.urlFor(
            attachment.path,
            attachment.contentType,
            attachment.name,
          );
        }
        return _storage.ref(attachment.path).getDownloadURL();
      });

  /// Remembers successes only, so a failed load can be retried.
  static Future<T> _cached<T>(
    Map<String, Future<T>> cache,
    String key,
    Future<T> Function() load,
  ) {
    final existing = cache[key];
    if (existing != null) return existing;
    if (cache.length >= 40) cache.remove(cache.keys.first);
    final future = load();
    cache[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object _) {
        cache.remove(key);
      },
    );
    return future;
  }

  /// Keeps the extension, drops characters that are unsafe in a file name.
  static String safeFileName(String value) {
    final clean = value
        .replaceAll(RegExp(r'[\x00-\x1f\\/:*?"<>|]'), '_')
        .trim();
    if (clean.isEmpty) return 'file';
    if (clean.length <= 120) return clean;
    final extension = ChatAttachment.extensionOf(clean);
    return '${clean.substring(0, 110)}.$extension';
  }
}
