import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Named routes come from MaterialApp's route table, which builds
/// `Route<dynamic>`. A typed call such as `pushNamed<bool>` then throws a type
/// error on tap and the screen never opens (this broke every Rate button).
void main() {
  test('named navigation is never typed with a result', () {
    final typed = RegExp(
      r'(pushNamed|pushReplacementNamed|popAndPushNamed|pushNamedAndRemoveUntil)<(?!void>|dynamic>|Object\?>)',
    );
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (typed.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}
