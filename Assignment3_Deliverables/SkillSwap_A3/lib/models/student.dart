// Map (const, key -> value): skill name -> category. Used for filter chips and search.
// Dart Maps & const collection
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
  final String name;
  final String email;
  final String department;
  final String teaches;
  final String wants;
  final double rating;
  final int reviews;
  final List<String> teachSkills;
  final List<String> learnSkills;
  final String bio;

  // Asset path of the avatar (nullable String?).
  // If null or empty, avatar displays the first letter of their name dynamically!
  final String? image;

  // const constructor with named and required parameters
  const Student({
    required this.name,
    this.email = '',
    required this.department,
    required this.teaches,
    required this.wants,
    required this.rating,
    this.reviews = 0,
    this.teachSkills = const [],
    this.learnSkills = const [],
    this.bio = 'Love coding, tech and learning new things. Let\'s exchange skills! 🚀',
    this.image,
  });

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
}

// Task 1: In-memory List of at least 5 dummy Student objects for Assignment 3.
const List<Student> dummyStudents = [
  Student(
    name: 'Ayesha Khan',
    email: 'ayesha.khan@skillswap.edu',
    department: 'SE - 2nd Year',
    teaches: 'UI/UX Design',
    wants: 'Web Development',
    rating: 4.9,
    reviews: 14,
    image: null, // Demonstrates first-letter 'A' fallback!
    teachSkills: ['UI/UX Design', 'Figma', 'Prototyping'],
    learnSkills: ['Flutter', 'Web Development'],
  ),
  Student(
    name: 'Sohail Ahmad',
    email: 'sohail.ahmad@skillswap.edu',
    department: 'CS - 3rd Year',
    teaches: 'Python',
    wants: 'Figma',
    rating: 4.8,
    reviews: 12,
    image: 'assets/images/student1.png',
    teachSkills: [
      'Python',
      'Web Development',
      'UI/UX Design',
      'Data Structures',
    ],
    learnSkills: ['Figma', 'Graphic Design', 'Machine Learning'],
  ),
  Student(
    name: 'Sara Ahmed',
    email: 'sara.ahmed@skillswap.edu',
    department: 'SE - 2nd Year',
    teaches: 'Graphic Design',
    wants: 'Python',
    rating: 4.6,
    reviews: 8,
    image: 'assets/images/student4.png',
    teachSkills: ['Design', 'Figma', 'Graphic Design'],
    learnSkills: ['Python', 'Dart'],
  ),
  Student(
    name: 'Usman Tariq',
    email: 'usman.tariq@skillswap.edu',
    department: 'CS - 4th Year',
    teaches: 'Data Science',
    wants: 'Devops',
    rating: 4.7,
    reviews: 10,
    image: 'assets/images/student3.png',
    teachSkills: ['Data Science', 'Machine Learning', 'Python'],
    learnSkills: ['Devops', 'Cloud'],
  ),
  Student(
    name: 'Hamza Malik',
    email: 'hamza.malik@skillswap.edu',
    department: 'BEE - 2nd Semester',
    teaches: 'Guitar',
    wants: 'English Speaking',
    rating: 4.2,
    reviews: 5,
    image: null, // Demonstrates first-letter 'H' fallback!
    teachSkills: ['Guitar', 'Music Theory'],
    learnSkills: ['English Speaking'],
  ),
  Student(
    name: 'Zainab Ali',
    email: 'zainab.ali@skillswap.edu',
    department: 'CS - 3rd Year',
    teaches: 'Flutter',
    wants: 'Data Science',
    rating: 4.9,
    reviews: 9,
    image: null,
    teachSkills: ['Flutter', 'Dart', 'Mobile UI'],
    learnSkills: ['Data Science', 'Python'],
  ),
];

