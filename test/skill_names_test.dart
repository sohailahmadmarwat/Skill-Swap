import 'package:flutter_test/flutter_test.dart';
import 'package:skill_swap/utils/skill_names.dart';

void main() {
  test(
    'cleans outer and repeated whitespace while preserving display case',
    () {
      expect(
        cleanSkillName('  UI/UX   Design\tBasics  '),
        'UI/UX Design Basics',
      );
    },
  );

  test('comparison keys ignore capitalization', () {
    expect(skillNameKey('  Java SCRIPT  '), 'java script');
    expect(
      cleanSkillName("O'Brien's C++ / UI & UX - (Level 1)"),
      "O'Brien's C++ / UI & UX - (Level 1)",
    );
    expect(() => cleanSkillName('Café'), throwsFormatException);
    expect(() => cleanSkillName('اردو'), throwsFormatException);
    expect(() => cleanSkillName('Skill_name'), throwsFormatException);
    expect(() => cleanSkillName('Skill|Name'), throwsFormatException);
  });

  test('rejects empty names and names over 60 characters', () {
    expect(() => cleanSkillName('  \t '), throwsFormatException);
    expect(
      () => cleanSkillName(List.filled(61, 'x').join()),
      throwsFormatException,
    );
    expect(
      cleanSkillName(List.filled(60, 'x').join()),
      List.filled(60, 'x').join(),
    );
  });

  test(
    'cleans and de-duplicates names by canonical key, keeping first label',
    () {
      expect(cleanSkillNames([' Python ', 'python  ', 'Dart', ' DART']), [
        'Python',
        'Dart',
      ]);
      expect(skillNameKeys([' Python ', 'python  ', 'Dart']), [
        'python',
        'dart',
      ]);
    },
  );

  test('ignores empty entries while cleaning a list', () {
    expect(cleanSkillNames(['', '  ', ' Figma  ']), ['Figma']);
    expect(cleanSkillNames([]), isEmpty);
  });

  test('stored values are shortened or skipped without throwing', () {
    expect(cleanStoredSkillName('   '), isNull);
    expect(cleanStoredSkillName(42), isNull);
    expect(
      cleanStoredSkillName(List.filled(80, 'x').join()),
      List.filled(60, 'x').join(),
    );
    expect(cleanStoredSkillKey('  PYTHON   BASICS  '), 'python basics');
    expect(cleanStoredSkillKey(''), isNull);
    expect(cleanStoredSkillNames([' Dart ', '', 9, 'x' * 70]), [
      'Dart',
      List.filled(60, 'x').join(),
    ]);
    expect(cleanStoredSkillKeys([' PYTHON ', '', null, 1]), ['python']);
    expect(cleanStoredSkillNames('not-a-list'), isEmpty);
    expect(cleanStoredSkillKeys('not-a-list'), isEmpty);
    expect(cleanStoredSkillNames(['Café', 'اردو', 'Skill|Name']), [
      'Café',
      'اردو',
      'Skill|Name',
    ]);
    expect(skillLabelMap(['اردو'], ['اردو']), {'اردو': 'اردو'});
  });
}
