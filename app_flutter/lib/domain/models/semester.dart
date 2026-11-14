class Semester {
  const Semester({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.totalTeachingWeeks,
    required this.week1StartDate,
    required this.isActive,
  });

  final String id;
  final String name;
  final String startDate;
  final String endDate;
  final int totalTeachingWeeks;
  final String week1StartDate;
  final bool isActive;
}
