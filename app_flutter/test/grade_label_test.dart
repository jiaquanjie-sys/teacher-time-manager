import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';

void main() {
  test('resolveClassGradeLabel uses institution gradeLabel not system default', () {
    const institutions = [
      SalaryInstitution(
        id: 'inst-default',
        name: '系统默认',
        teacherName: '',
        isDefault: true,
        gradeRates: [
          InstitutionGradeRate(
            gradeLevel: 'senior_1',
            gradeLabel: '高一',
            hourlyRate: 90,
            trialRate: 30,
            conversionRewardHours: 0,
            sortOrder: 1,
          ),
        ],
      ),
      SalaryInstitution(
        id: 'inst-a',
        name: '某机构',
        teacherName: '',
        isDefault: false,
        gradeRates: [
          InstitutionGradeRate(
            gradeLevel: 'senior_1',
            gradeLabel: '高一（机构A）',
            hourlyRate: 120,
            trialRate: 40,
            conversionRewardHours: 0,
            sortOrder: 1,
          ),
        ],
      ),
    ];

    expect(
      resolveClassGradeLabel('senior_1', 'inst-a', institutions),
      '高一（机构A）',
    );
    expect(
      resolveClassGradeLabel('senior_1', null, institutions),
      isNot('高一（机构A）'),
    );
    expect(
      resolveClassGradeLabel('senior_1', 'inst-default', institutions),
      '高一',
    );
  });
}
