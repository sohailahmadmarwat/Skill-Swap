// Map (const, key -> value): skill name -> category. Used for filter chips and search.
// Dart Maps & const collection
import '../utils/skill_names.dart';

const Map<String, String> skillCategories = {
  'Flutter': 'Coding',
  'Python': 'Coding',
  'JavaScript': 'Coding',
  'Web Development': 'Coding',
  'ML/AI Developer': 'Coding',
  'Data Science': 'Coding',
  'Data Structures': 'Coding',
  'Graphic Design': 'Design',
  'UI/UX Design': 'Design',
  'Figma': 'Design',
  'English': 'Languages',
  'English Speaking': 'Languages',
  'Spanish': 'Languages',
  'Guitar': 'Music',
  'Piano': 'Music',
  'Sports': 'Sports',
  'Academic': 'Academic',
};

// Function: finds the category of a skill (case-insensitive), or 'Others'.
// Dart Functions, while loop, conditional operator
String categoryOf(String skill) {
  final wanted = skill.trim().toLowerCase();
  final entries = skillCategories.entries.toList();
  var i = 0;
  while (i < entries.length) {
    if (entries[i].key.toLowerCase() == wanted) return entries[i].value;
    i++;
  }
  return 'Others';
}

// Class: Model representing a student
// Dart Classes, final fields, data types (String, double, int, nullable String?)
class Student {
  final String? id;
  final String name;
  final String department;
  final String teaches;
  final String wants;
  final double rating;
  final int reviews;
  final List<String> teachSkills;
  final List<String> learnSkills;
  final List<String> teachSkillKeys;
  final List<String> learnSkillKeys;
  final String bio;

  // Local asset path or authenticated Firebase Storage object path.
  // If null or empty, avatar displays the first letter of their name dynamically!
  final String? image;

  // Optional custom profile cover photo (Storage path or HTTP(S) URL).
  // If null or empty, falls back to assets/images/cover.jpg.
  final String? coverPhoto;

  // const constructor with named and required parameters
  const Student({
    this.id,
    required this.name,
    required this.department,
    required this.teaches,
    required this.wants,
    required this.rating,
    this.reviews = 0,
    this.teachSkills = const [],
    this.learnSkills = const [],
    this.teachSkillKeys = const [],
    this.learnSkillKeys = const [],
    this.bio = '',
    this.image,
    this.coverPhoto,
  });

  factory Student.fromFirestore(
    String id,
    Map<String, dynamic> data, {
    String? storageBucket,
    String? storageProjectId,
    bool requireOwnedStorageUrls = false,
  }) {
    String? readPhotoReference(
      Object? value, {
      String fieldName = 'photoPath',
      String objectName = 'avatar',
    }) {
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Invalid "$fieldName" in student profile.');
      }
      if (value.isEmpty) return null;

      final expectedPath = 'profile_photos/$id/$objectName';
      if (value == expectedPath) return expectedPath;

      final uri = Uri.tryParse(value);
      if (uri == null ||
          !const ['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          value.contains(RegExp(r'\s')) ||
          value.length > 2048) {
        throw FormatException('Invalid "$fieldName" in student profile.');
      }

      if (uri.host == 'firebasestorage.googleapis.com') {
        final segments = uri.pathSegments;
        final bucketMarker = segments.indexOf('b');
        final objectMarker = segments.indexOf('o');
        final hasObjectPath =
            bucketMarker >= 0 &&
            bucketMarker + 1 < segments.length &&
            objectMarker >= 0 &&
            objectMarker > bucketMarker + 1 &&
            objectMarker + 1 < segments.length;
        final ownedBuckets = {
          ?storageBucket,
          if (storageProjectId != null) '$storageProjectId.appspot.com',
        };
        if (hasObjectPath &&
            ownedBuckets.contains(segments[bucketMarker + 1])) {
          try {
            final objectPath = Uri.decodeComponent(
              segments.skip(objectMarker + 1).join('/'),
            );
            if (objectPath == expectedPath) return expectedPath;
          } on FormatException {
            throw const FormatException(
              'Invalid Firebase Storage URL in student profile.',
            );
          }
        }
        if (requireOwnedStorageUrls) {
          throw const FormatException(
            'Cannot safely identify Firebase Storage URL in student profile.',
          );
        }
      }

      return value;
    }

    String readString(String key, {String? legacyKey, String? defaultValue}) {
      final value = data[key] ?? (legacyKey == null ? null : data[legacyKey]);
      if (value == null && defaultValue != null) return defaultValue;
      if (value is String) return value;
      throw FormatException('Invalid or missing "$key" in student profile.');
    }

    List<String> readStringList(String key, String legacyValue) {
      final value = data[key];
      if (value is List) {
        final skills = cleanStoredSkillNames(value);
        if (skills.isNotEmpty || legacyValue.isEmpty) return skills;
      }
      return cleanStoredSkillNames(
        legacyValue.isEmpty ? const [] : [legacyValue],
      );
    }

    List<String> readKeyList(String key) {
      return cleanStoredSkillKeys(data[key]);
    }

    final ratingValue = data['rating'];
    if (ratingValue != null && ratingValue is! num) {
      throw const FormatException('Invalid "rating" in student profile.');
    }
    final reviewsValue = data['reviews'];
    if (reviewsValue != null && reviewsValue is! num) {
      throw const FormatException('Invalid "reviews" in student profile.');
    }
    final photoPathValue = data['photoPath'] ?? data['image'];
    if (photoPathValue != null && photoPathValue is! String) {
      throw const FormatException('Invalid "photoPath" in student profile.');
    }

    final legacyTeaches = cleanStoredSkillName(data['teaches']) ?? '';
    final legacyWants = cleanStoredSkillName(data['wants']) ?? '';
    final teachSkills = readStringList('teachSkills', legacyTeaches);
    final learnSkills = readStringList('learnSkills', legacyWants);
    final teachSkillKeys = readKeyList('teachSkillKeys');
    final learnSkillKeys = readKeyList('learnSkillKeys');
    final photoPath = readPhotoReference(photoPathValue);
    final coverPhotoPath = readPhotoReference(
      data['coverPhotoPath'],
      fieldName: 'coverPhotoPath',
      objectName: 'cover',
    );

    return Student(
      id: id,
      name: readString('displayName', legacyKey: 'name'),
      department: readString('department', defaultValue: 'CS - 2nd Year'),
      teaches: legacyTeaches.isNotEmpty
          ? legacyTeaches
          : teachSkills.isNotEmpty
          ? teachSkills.first
          : '',
      wants: legacyWants.isNotEmpty
          ? legacyWants
          : learnSkills.isNotEmpty
          ? learnSkills.first
          : '',
      rating: (ratingValue as num?)?.toDouble() ?? 0,
      reviews: (reviewsValue as num?)?.toInt() ?? 0,
      teachSkills: teachSkills,
      learnSkills: learnSkills,
      teachSkillKeys: teachSkillKeys,
      learnSkillKeys: learnSkillKeys,
      bio: readString('bio', defaultValue: ''),
      image: photoPath,
      coverPhoto: coverPhotoPath,
    );
  }

  Map<String, dynamic> toFirestore() {
    final coverRef = _photoReferenceForFirestore(
      coverPhoto,
      objectName: 'cover',
    );
    return {
      'displayName': name,
      'department': department,
      'teachSkills': teachSkills,
      'learnSkills': learnSkills,
      'teachSkillKeys': teachSkillKeys,
      'learnSkillKeys': learnSkillKeys,
      'bio': bio,
      'photoPath': _photoReferenceForFirestore(image, objectName: 'avatar'),
      'coverPhotoPath': ?coverRef,
    };
  }

  String? _photoReferenceForFirestore(
    String? raw, {
    required String objectName,
  }) {
    final value = raw?.trim();
    if (value == null || value.isEmpty) return null;
    if (value == 'profile_photos/$id/$objectName') return value;

    final uri = Uri.tryParse(value);
    if (uri == null ||
        !const ['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        value.contains(RegExp(r'\s')) ||
        value.length > 2048) {
      throw const FormatException('Invalid profile photo reference.');
    }
    return value;
  }

  // Getter: Extracts the first letter of the student's name for avatar fallback
  // Dart String indexing, toUpperCase(), conditional operator
  String get firstLetter =>
      name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';

  // Getter with arrow function (=>): category of the skill this student teaches
  String get category => categoryOf(teaches);

  // Record: both skills of a swap bundled in one value (Dart Records)
  (String, String) get skillPair => (teaches, wants);

  // Conditional operator: brand-new students show 'New', otherwise rating string
  String get ratingLabel => rating == 0 ? 'New' : '$rating';

  bool get teachSkillsNeedKeyRefresh =>
      teachSkills.any((skill) => !teachSkillKeys.contains(skillNameKey(skill)));
  bool get learnSkillsNeedKeyRefresh =>
      learnSkills.any((skill) => !learnSkillKeys.contains(skillNameKey(skill)));
}
