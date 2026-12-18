const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
  'Saturday', 'Sunday',
];

/// For example "4:05 PM", in this device's time zone.
String clockTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
}

/// For example "17 Dec", with the year when it is another one.
String shortDate(DateTime value, {DateTime? now}) {
  final local = value.toLocal();
  final year = local.year == (now ?? DateTime.now()).year
      ? ''
      : ' ${local.year}';
  return '${local.day} ${_months[local.month - 1]}$year';
}

int _daysAgo(DateTime local, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(local.year, local.month, local.day)).inDays;

/// "Today", "Yesterday", a weekday this week, or a date.
String dayLabel(DateTime value, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final local = value.toLocal();
  return switch (_daysAgo(local, today)) {
    0 => 'Today',
    1 => 'Yesterday',
    > 1 && < 7 => _days[local.weekday - 1],
    _ => shortDate(value, now: today),
  };
}

/// The time today, otherwise the day. Used in lists.
String listTime(DateTime value, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return _daysAgo(value.toLocal(), today) == 0
      ? clockTime(value)
      : dayLabel(value, now: today);
}

String lastSeenLabel(DateTime value, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = _daysAgo(value.toLocal(), today);
  if (days > 1) return 'last seen ${shortDate(value, now: today)}';
  return 'last seen ${days == 1 ? 'yesterday' : 'today'} '
      'at ${clockTime(value)}';
}
