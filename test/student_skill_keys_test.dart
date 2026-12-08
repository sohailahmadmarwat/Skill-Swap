import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/models/student.dart';

void main() {
  test(
    'legacy labels load without keys and bad stored skills are sanitized',
    () {
      final student = Student.fromFirestore('uid', {
        'displayName': 'Legacy user',
        'teaches': '  Old   Skill  ',
        'wants': List.filled(70, 'x').join(),
        'teachSkills': [' Dart ', '', 4, List.filled(70, 'z').join()],
        'learnSkills': 'malformed-list',
        'teachSkillKeys': [' DART ', '', null, 5],
        'learnSkillKeys': ['x' * 70],
      });

      expect(student.teachSkills, ['Dart', List.filled(60, 'z').join()]);
      expect(student.learnSkills, [List.filled(60, 'x').join()]);
      expect(student.teachSkillKeys, ['dart']);
      expect(student.learnSkillKeys, [List.filled(60, 'x').join()]);
      expect(student.teaches, 'Old Skill');
      expect(student.teachSkillsNeedKeyRefresh, isTrue);
    },
  );

  test(
    'legacy labels without keys remain available for display and prompt refresh',
    () {
      final student = Student.fromFirestore('uid', {
        'displayName': 'Legacy user',
        'teaches': 'Python',
        'wants': 'Dart',
      });

      expect(student.teachSkills, ['Python']);
      expect(student.learnSkills, ['Dart']);
      expect(student.teachSkillKeys, isEmpty);
      expect(student.learnSkillKeys, isEmpty);
      expect(student.teachSkillsNeedKeyRefresh, isTrue);
      expect(student.learnSkillsNeedKeyRefresh, isTrue);
    },
  );

  test('serialization writes labels and canonical keys, not legacy fields', () {
    const student = Student(
      name: 'New user',
      department: 'CS',
      teaches: 'Python',
      wants: 'Dart',
      rating: 0,
      teachSkills: ['Python'],
      learnSkills: ['Dart'],
      teachSkillKeys: ['python'],
      learnSkillKeys: ['dart'],
    );

    final data = student.toFirestore();
    expect(data['teachSkills'], ['Python']);
    expect(data['learnSkills'], ['Dart']);
    expect(data['teachSkillKeys'], ['python']);
    expect(data['learnSkillKeys'], ['dart']);
    expect(data.containsKey('teaches'), isFalse);
    expect(data.containsKey('wants'), isFalse);
  });
}
