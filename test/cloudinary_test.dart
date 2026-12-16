import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skill_swap/services/cloudinary.dart';

void main() {
  CloudinaryUpload upload(MockClientHandler handler) =>
      Cloudinary(newClient: () => MockClient(handler)).upload(
        path: 'chat_media/r/u/m',
        contentType: 'audio/mp4',
        fileName: 'voice.m4a',
        bytes: Uint8List.fromList([1, 2, 3]),
      );

  test('a file is sent under the address the chat will read', () async {
    late http.Request sent;
    final result = upload((request) async {
      sent = request;
      return http.Response(
        '{"secure_url":"https://x/y","public_id":"chat_media/r/u/m"}',
        200,
      );
    });
    expect(await result.url, 'https://x/y');
    expect(sent.url.path, endsWith('/video/upload'));
    expect(sent.body, contains('chat_media/r/u/m'));
    expect(
      Cloudinary.urlFor('chat_media/r/u/m', 'audio/mp4', 'voice.m4a'),
      endsWith('/video/upload/chat_media/r/u/m.m4a'),
    );
  });

  test('a refused file reports that storage is unavailable', () {
    final result = upload(
      (_) async => http.Response('{"error":{"message":"no preset"}}', 400),
    );
    expect(
      result.url,
      throwsA(
        isA<FirebaseException>().having(
          (error) => error.code,
          'code',
          'bucket-not-found',
        ),
      ),
    );
  });

  test('a document keeps its type and downloads under its own name', () {
    expect(
      Cloudinary.urlFor('chat_media/r/u/m', 'text/plain', 'My notes, v1.2.TXT'),
      endsWith(
        '/raw/upload/fl_attachment:My%20notes%20v12/chat_media/r/u/m.txt',
      ),
    );
  });

  test('documents and pictures go to their own sections', () {
    expect(Cloudinary.resourceType('application/pdf'), 'raw');
    expect(Cloudinary.resourceType('text/plain'), 'raw');
    expect(Cloudinary.resourceType('image/png'), 'image');
    expect(Cloudinary.resourceType('video/mp4'), 'video');
  });
}
