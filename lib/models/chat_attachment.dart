enum AttachmentKind { image, video, voice, file }

/// A photo, video, voice message or document stored online and linked from
/// a chat message.
class ChatAttachment {
  const ChatAttachment({
    required this.kind,
    required this.path,
    required this.name,
    required this.contentType,
    required this.size,
    this.duration,
  });

  /// Cloudinary's free plan refuses larger photos and documents.
  static const maxBytes = 10 * 1024 * 1024;
  static const maxVideoBytes = 100 * 1024 * 1024;

  /// Short enough that a recording from a phone stays under [maxVideoBytes].
  static const maxVideoRecording = Duration(seconds: 30);
  static const maxVoiceLength = Duration(minutes: 3);

  /// Documents that can be sent. Programs, scripts and web pages are left out
  /// on purpose. Keep in step with storage.rules.
  static const documentTypes = {
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'txt': 'text/plain',
    'csv': 'text/csv',
  };

  static const imageTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  static const videoTypes = {
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
    '3gp': 'video/3gpp',
  };

  static int maxBytesFor(AttachmentKind kind) =>
      kind == AttachmentKind.video ? maxVideoBytes : maxBytes;

  static String extensionOf(String name) =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';

  static String pathFor({
    required String requestId,
    required String senderUid,
    required String messageId,
  }) => 'chat_media/$requestId/$senderUid/$messageId';

  factory ChatAttachment.fromMap(Map<String, dynamic> data) {
    final kind = AttachmentKind.values.asNameMap()[data['kind']];
    final path = data['path'];
    final name = data['name'];
    final contentType = data['contentType'];
    final size = data['size'];
    final durationMs = data['durationMs'];
    if (kind == null ||
        path is! String ||
        !path.startsWith('chat_media/') ||
        name is! String ||
        contentType is! String ||
        size is! int) {
      throw const FormatException('Invalid attachment in chat message.');
    }
    return ChatAttachment(
      kind: kind,
      path: path,
      name: name,
      contentType: contentType,
      size: size,
      duration: durationMs is int ? Duration(milliseconds: durationMs) : null,
    );
  }

  final AttachmentKind kind;
  final String path;
  final String name;
  final String contentType;
  final int size;
  final Duration? duration;

  /// Shown in the conversation list.
  String get label => switch (kind) {
    AttachmentKind.image => 'Photo',
    AttachmentKind.video => 'Video',
    AttachmentKind.voice => 'Voice message',
    AttachmentKind.file => name,
  };

  String get sizeLabel => formatBytes(size);

  Map<String, dynamic> toMap() => {
    'kind': kind.name,
    'path': path,
    'name': name,
    'contentType': contentType,
    'size': size,
    if (duration != null) 'durationMs': duration!.inMilliseconds,
  };
}

String formatBytes(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

String formatLength(Duration value) =>
    '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
