class LocalTimeResolution {
  const LocalTimeResolution(this.utcInstants);

  final List<DateTime> utcInstants;

  bool get isNonexistent => utcInstants.isEmpty;
  bool get isAmbiguous => utcInstants.length > 1;
}

typedef UtcToLocal = DateTime Function(DateTime utcInstant);

LocalTimeResolution resolveLocalTime({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  Iterable<Duration>? possibleOffsets,
  UtcToLocal? utcToLocal,
}) {
  final wallClockUtc = DateTime.utc(year, month, day, hour, minute);
  if (wallClockUtc.year != year ||
      wallClockUtc.month != month ||
      wallClockUtc.day != day ||
      wallClockUtc.hour != hour ||
      wallClockUtc.minute != minute) {
    return const LocalTimeResolution([]);
  }

  final offsets = possibleOffsets ?? _nearbyLocalOffsets(year, month, day);
  final toLocal = utcToLocal ?? _toLocal;
  final candidates = <DateTime>[];
  for (final offset in offsets.toSet()) {
    final candidate = wallClockUtc.subtract(offset);
    final local = toLocal(candidate);
    if (local.year == year &&
        local.month == month &&
        local.day == day &&
        local.hour == hour &&
        local.minute == minute &&
        !candidates.any((value) => value.isAtSameMomentAs(candidate))) {
      candidates.add(candidate);
    }
  }

  candidates.sort();
  return LocalTimeResolution(List<DateTime>.unmodifiable(candidates));
}

Set<Duration> _nearbyLocalOffsets(int year, int month, int day) {
  final offsets = <Duration>{};
  for (var dayOffset = -2; dayOffset <= 2; dayOffset++) {
    for (final hour in [0, 6, 12, 18]) {
      offsets.add(DateTime(year, month, day + dayOffset, hour).timeZoneOffset);
    }
  }
  return offsets;
}

DateTime _toLocal(DateTime utcInstant) => utcInstant.toLocal();
