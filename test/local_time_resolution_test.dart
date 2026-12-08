import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/utils/local_time_resolution.dart';

void main() {
  test('resolves an ordinary local time to its exact UTC instant', () {
    final expectedLocal = DateTime(2026, 12, 2, 10, 15);
    final resolution = resolveLocalTime(
      year: expectedLocal.year,
      month: expectedLocal.month,
      day: expectedLocal.day,
      hour: expectedLocal.hour,
      minute: expectedLocal.minute,
    );

    expect(resolution.isNonexistent, isFalse);
    expect(resolution.isAmbiguous, isFalse);
    expect(resolution.utcInstants.single, expectedLocal.toUtc());
  });

  test('rejects a local time skipped by a spring-forward transition', () {
    final resolution = resolveLocalTime(
      year: 2026,
      month: 3,
      day: 8,
      hour: 2,
      minute: 30,
      possibleOffsets: const [Duration(hours: -5), Duration(hours: -4)],
      utcToLocal: (utcInstant) => utcInstant.add(
        utcInstant.isBefore(DateTime.utc(2026, 3, 8, 7))
            ? const Duration(hours: -5)
            : const Duration(hours: -4),
      ),
    );

    expect(resolution.isNonexistent, isTrue);
    expect(resolution.utcInstants, isEmpty);
  });

  test('returns both UTC instants for a repeated fall-back local time', () {
    final resolution = resolveLocalTime(
      year: 2026,
      month: 11,
      day: 1,
      hour: 1,
      minute: 30,
      possibleOffsets: const [Duration(hours: -4), Duration(hours: -5)],
      utcToLocal: (utcInstant) => utcInstant.add(
        utcInstant.isBefore(DateTime.utc(2026, 11, 1, 6))
            ? const Duration(hours: -4)
            : const Duration(hours: -5),
      ),
    );

    expect(resolution.isAmbiguous, isTrue);
    expect(resolution.utcInstants, [
      DateTime.utc(2026, 11, 1, 5, 30),
      DateTime.utc(2026, 11, 1, 6, 30),
    ]);
  });

  test('rejects out-of-range calendar values', () {
    final resolution = resolveLocalTime(
      year: 2026,
      month: 2,
      day: 30,
      hour: 10,
      minute: 15,
    );

    expect(resolution.isNonexistent, isTrue);
  });
}
