import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';

void main() {
  test('parse empty or junk falls back to default', () {
    expect(parseLessonDurationPresets(null), kDefaultLessonDurationPresets);
    expect(parseLessonDurationPresets(''), kDefaultLessonDurationPresets);
    expect(parseLessonDurationPresets('abc'), kDefaultLessonDurationPresets);
    expect(parseLessonDurationPresets('5,999'), kDefaultLessonDurationPresets);
  });

  test('parse keeps valid minutes sorted unique', () {
    expect(parseLessonDurationPresets('90,40,40,80'), [40, 80, 90]);
    expect(encodeLessonDurationPresets([90, 40, 80]), '40,80,90');
  });

  test('presetsForInstitutionId resolves institution or default', () {
    const institutions = [
      SalaryInstitution(
        id: 'a',
        name: '甲',
        teacherName: '',
        isDefault: false,
        gradeRates: [],
        lessonDurationPresets: [45, 80],
      ),
    ];
    expect(presetsForInstitutionId('a', institutions), [45, 80]);
    expect(
      presetsForInstitutionId(null, institutions),
      kDefaultLessonDurationPresets,
    );
    expect(
      presetsForInstitutionId('missing', institutions),
      kDefaultLessonDurationPresets,
    );
  });
}
