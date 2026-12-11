import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';
import 'package:skill_swap/services/cloud_firestore_services.dart';

void main() {
  group('Student Firestore mapping', () {
    test('round trips profile fields and document ID', () {
      const student = Student(
        id: 'user-123',
        name: 'Sam Student',
        department: 'CS - 2nd Year',
        teaches: 'Python',
        wants: 'Figma',
        rating: 4.5,
        reviews: 8,
        teachSkills: ['Python', 'Dart'],
        learnSkills: ['Figma'],
        bio: 'Ready to exchange skills.',
        image: 'profile_photos/user-123/avatar',
      );

      final restored = Student.fromFirestore('user-123', student.toFirestore());

      expect(restored.id, student.id);
      expect(restored.name, student.name);
      expect(restored.department, student.department);
      expect(restored.teaches, student.teaches);
      expect(restored.wants, student.wants);
      expect(restored.rating, 0);
      expect(restored.reviews, 0);
      expect(restored.teachSkills, student.teachSkills);
      expect(restored.learnSkills, student.learnSkills);
      expect(restored.bio, student.bio);
      expect(restored.image, student.image);
      expect(student.toFirestore(), containsPair('displayName', student.name));
      expect(
        student.toFirestore(),
        containsPair('photoPath', 'profile_photos/user-123/avatar'),
      );
      expect(student.toFirestore(), isNot(contains('email')));
    });

    test('round trips optional coverPhotoPath and rejects invalid paths', () {
      const student = Student(
        id: 'user-123',
        name: 'Sam Student',
        department: 'CS - 2nd Year',
        teaches: 'Python',
        wants: 'Figma',
        rating: 0,
        teachSkills: ['Python'],
        learnSkills: ['Figma'],
        coverPhoto: 'profile_photos/user-123/cover',
      );

      final map = student.toFirestore();
      expect(
        map,
        containsPair('coverPhotoPath', 'profile_photos/user-123/cover'),
      );
      final restored = Student.fromFirestore('user-123', map);
      expect(restored.coverPhoto, 'profile_photos/user-123/cover');

      expect(
        () => Student.fromFirestore('user-123', {
          'displayName': 'Sam Student',
          'coverPhotoPath': 'profile_photos/other-user/cover',
        }),
        throwsFormatException,
      );
    });

    test('rejects malformed profile field types', () {
      expect(
        () => Student.fromFirestore('user-123', {
          'name': 123,
          'teaches': 'Python',
          'wants': 'Figma',
        }),
        throwsFormatException,
      );
    });

    test('uses legacy teach and learn fields when skill lists are absent', () {
      final restored = Student.fromFirestore('user-123', {
        'name': 'Sam Student',
        'teaches': 'Python',
        'wants': 'Figma',
      });

      expect(restored.teachSkills, ['Python']);
      expect(restored.learnSkills, ['Figma']);
    });

    test('converts an owned legacy Storage URL to its protected object path', () {
      final restored = Student.fromFirestore('user-123', {
        'name': 'Sam Student',
        'teaches': 'Python',
        'wants': 'Figma',
        'image':
            'https://firebasestorage.googleapis.com/v0/b/skill-swap-89bf0.firebasestorage.app/o/profile_photos%2Fuser-123%2Favatar?alt=media&token=legacy-token',
      }, storageBucket: 'skill-swap-89bf0.firebasestorage.app');

      expect(restored.image, 'profile_photos/user-123/avatar');
    });

    test('converts the legacy default bucket for the configured project', () {
      final restored = Student.fromFirestore('user-123', {
        'name': 'Sam Student',
        'teaches': 'Python',
        'wants': 'Figma',
        'image':
            'https://firebasestorage.googleapis.com/v0/b/skill-swap-89bf0.appspot.com/o/profile_photos%2Fuser-123%2Favatar?alt=media&token=legacy-token',
      }, storageProjectId: 'skill-swap-89bf0');

      expect(restored.image, 'profile_photos/user-123/avatar');
    });

    test('preserves a valid external photo URL', () {
      const photoUrl = 'https://lh3.googleusercontent.com/profile-photo';
      final restored = Student.fromFirestore('user-123', {
        'name': 'Sam Student',
        'teaches': 'Python',
        'wants': 'Figma',
        'image': photoUrl,
      });

      expect(restored.image, photoUrl);
      expect(restored.toFirestore()['photoPath'], photoUrl);
    });

    test('preserves a Firebase Storage URL when its bucket is unknown', () {
      const photoUrl =
          'https://firebasestorage.googleapis.com/v0/b/other-project/o/profile_photos%2Fuser-123%2Favatar?alt=media&token=legacy-token';
      final restored = Student.fromFirestore('user-123', {
        'name': 'Sam Student',
        'teaches': 'Python',
        'wants': 'Figma',
        'image': photoUrl,
      }, storageBucket: 'skill-swap-89bf0.firebasestorage.app');

      expect(restored.image, photoUrl);
      expect(
        () => LegacyProfileMigrationPlan('user-123', {
          'name': 'Sam Student',
          'teaches': 'Python',
          'wants': 'Figma',
          'image': photoUrl,
        }, storageBucket: 'skill-swap-89bf0.firebasestorage.app'),
        throwsFormatException,
      );
    });

    test('rejects malformed or unsupported legacy photo references', () {
      for (final image in [
        'not a URL',
        'file:///local/photo.png',
        'https://user:password@example.com/photo.png',
      ]) {
        expect(
          () => Student.fromFirestore('user-123', {
            'name': 'Sam Student',
            'teaches': 'Python',
            'wants': 'Figma',
            'image': image,
          }),
          throwsFormatException,
        );
      }
    });

    test(
      'migration preserves aggregates privately and omits them publicly',
      () {
        final plan = LegacyProfileMigrationPlan('user-123', {
          'name': 'Sam Student',
          'department': 'CS - 2nd Year',
          'teaches': 'Python',
          'wants': 'Figma',
          'rating': 4.7,
          'reviews': 12,
          'bio': 'Preserve this profile information.',
          'image': 'https://lh3.googleusercontent.com/profile-photo',
        });

        expect(plan.profile.rating, 4.7);
        expect(plan.profile.reviews, 12);
        expect(plan.publicProfileData['displayName'], 'Sam Student');
        expect(plan.publicProfileData['department'], 'CS - 2nd Year');
        expect(
          plan.publicProfileData['bio'],
          'Preserve this profile information.',
        );
        expect(
          plan.publicProfileData['photoPath'],
          'https://lh3.googleusercontent.com/profile-photo',
        );
        expect(plan.publicProfileData, isNot(contains('rating')));
        expect(plan.publicProfileData, isNot(contains('reviews')));
        expect(plan.privateFieldDeletions, isNot(contains('rating')));
        expect(plan.privateFieldDeletions, isNot(contains('reviews')));
      },
    );

    test('invalid photo data fails migration planning before cleanup', () {
      expect(
        () => LegacyProfileMigrationPlan('user-123', {
          'name': 'Sam Student',
          'teaches': 'Python',
          'wants': 'Figma',
          'image': 'file:///private/photo.png',
        }),
        throwsFormatException,
      );
    });

    test(
      'public serialization never includes client-controlled aggregates',
      () {
        const student = Student(
          id: 'user-123',
          name: 'Sam Student',
          department: 'CS - 2nd Year',
          teaches: 'Python',
          wants: 'Figma',
          rating: 5,
          reviews: 99,
        );

        expect(student.toFirestore(), isNot(contains('rating')));
        expect(student.toFirestore(), isNot(contains('reviews')));
      },
    );
  });
}
