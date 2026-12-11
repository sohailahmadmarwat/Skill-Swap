const int maxSkillNameLength = 60;
final RegExp _allowedSkillName = RegExp(
  r"^[A-Za-z0-9+#./&()'-]+(?: [A-Za-z0-9+#./&()'-]+)*$",
);

/// Trims a skill label and replaces every run of whitespace with one space.
/// Throws [FormatException] when the cleaned label is empty or too long.
String cleanSkillName(String value) {
  final cleaned = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (cleaned.isEmpty) {
    throw const FormatException('Enter a skill name.');
  }
  if (cleaned.length > maxSkillNameLength) {
    throw const FormatException('Skill names must be 60 characters or fewer.');
  }
  if (!_allowedSkillName.hasMatch(cleaned)) {
    throw const FormatException(
      'Use English letters, numbers, spaces, and these symbols: + # . / & - ( ) \'.',
    );
  }
  return cleaned;
}

/// Returns the comparison key: a cleaned skill label in lowercase.
String skillNameKey(String value) =>
    (cleanStoredSkillName(value) ?? '').toLowerCase();

/// Cleans labels, removes duplicate keys, and keeps the first display label.
List<String> cleanSkillNames(Iterable<String> values) {
  final labelsByKey = <String, String>{};
  for (final value in values) {
    if (value.trim().isEmpty) continue;
    final label = cleanSkillName(value);
    labelsByKey.putIfAbsent(skillNameKey(label), () => label);
  }
  return List<String>.unmodifiable(labelsByKey.values);
}

List<String> skillNameKeys(Iterable<String> values) =>
    cleanStoredSkillKeys(cleanStoredSkillNames(values));

/// Safely reads untrusted persisted skill data without surfacing validation errors.
String? cleanStoredSkillName(Object? value) {
  if (value is! String) return null;
  final cleaned = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (cleaned.isEmpty) return null;
  return cleaned.length > maxSkillNameLength
      ? cleaned.substring(0, maxSkillNameLength).trimRight()
      : cleaned;
}

String? cleanStoredSkillKey(Object? value) {
  final cleaned = cleanStoredSkillName(value);
  return cleaned?.toLowerCase();
}

List<String> cleanStoredSkillNames(Object? value) {
  if (value is! List) return const [];
  final labelsByKey = <String, String>{};
  for (final item in value) {
    final label = cleanStoredSkillName(item);
    if (label != null) {
      labelsByKey.putIfAbsent(skillNameKey(label), () => label);
    }
  }
  return List<String>.unmodifiable(labelsByKey.values);
}

List<String> cleanStoredSkillKeys(Object? value) {
  if (value is! List) return const [];
  final keys = <String>{};
  for (final item in value) {
    final key = cleanStoredSkillKey(item);
    if (key != null) keys.add(key);
  }
  return List<String>.unmodifiable(keys);
}

/// Reconciles labels and stored keys, deriving keys for pre-key profiles.
Map<String, String> skillLabelMap(
  Iterable<String> labels,
  Iterable<String> keys,
) {
  final result = <String, String>{};
  for (final label in cleanStoredSkillNames(labels.toList())) {
    result[skillNameKey(label)] = label;
  }
  for (final key in keys) {
    final cleanedKey = skillNameKey(key);
    if (cleanedKey.isNotEmpty) {
      result.putIfAbsent(cleanedKey, () => cleanStoredSkillName(key)!);
    }
  }
  return result;
}
