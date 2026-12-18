import '../models/student.dart';
import 'skill_names.dart';

/// How long typing must pause before the results change.
const searchDelay = Duration(milliseconds: 300);

String normalizeSearch(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Every skill a student teaches, once each.
List<String> teachingSkills(Student student) => skillLabelMap([
  ...student.teachSkills,
  student.teaches,
], student.teachSkillKeys).values.toList();

/// Every skill a student wants to learn, once each.
List<String> learningSkills(Student student) => skillLabelMap([
  ...student.learnSkills,
  student.wants,
], student.learnSkillKeys).values.toList();

/// Matches a name, department, skill or category, ignoring upper case.
bool matchesSearch(Student student, String query) {
  final wanted = normalizeSearch(query);
  if (wanted.isEmpty) return true;
  final skills = [...teachingSkills(student), ...learningSkills(student)];
  return [
    student.name,
    student.department,
    ...skills,
    // "Others" says nothing about a student, so it is not searchable.
    ...skills.map(categoryOf).where((category) => category != 'Others'),
  ].any((value) => normalizeSearch(value).contains(wanted));
}

bool teachesCategory(Student student, String category) =>
    teachingSkills(student).any((skill) => categoryOf(skill) == category);
