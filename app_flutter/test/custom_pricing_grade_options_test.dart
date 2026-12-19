import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/tutoring_page.dart';

SalaryInstitution _sike() {
  return const SalaryInstitution(
    id: 'inst-sike',
    name: '私课',
    teacherName: '',
    isDefault: false,
    calcMode: 'rules',
    gradeRates: [
      InstitutionGradeRate(
        gradeLevel: 'junior_high',
        gradeLabel: '初中',
        hourlyRate: 0,
        trialRate: 0,
        conversionRewardHours: 0,
        sortOrder: 1,
      ),
      InstitutionGradeRate(
        gradeLevel: 'senior_1',
        gradeLabel: '高一',
        hourlyRate: 0,
        trialRate: 0,
        conversionRewardHours: 0,
        sortOrder: 2,
      ),
      InstitutionGradeRate(
        gradeLevel: 'senior_2',
        gradeLabel: '高二',
        hourlyRate: 0,
        trialRate: 0,
        conversionRewardHours: 0,
        sortOrder: 3,
      ),
      InstitutionGradeRate(
        gradeLevel: 'senior_3',
        gradeLabel: '高三',
        hourlyRate: 0,
        trialRate: 0,
        conversionRewardHours: 0,
        sortOrder: 4,
      ),
      InstitutionGradeRate(
        gradeLevel: 'custom_1',
        gradeLabel: '专升本',
        hourlyRate: 0,
        trialRate: 0,
        conversionRewardHours: 0,
        sortOrder: 5,
      ),
    ],
  );
}

TutoringClass _customStudent({
  required String gradeLevel,
  String? institutionId = 'inst-sike',
}) {
  return TutoringClass(
    id: 'stu-1',
    name: '启航专升本',
    subject: '',
    gradeLevel: gradeLevel,
    customHourlyRate: 133.33,
    institutionId: institutionId,
    defaultDurationMinutes: 60,
    defaultLocation: '',
    province: '',
    city: '',
    textbookVersionPreset: '',
    textbookVersionCustom: '',
    academicPerformance: '',
    schoolProgress: '',
    isActive: true,
  );
}

void main() {
  test('自定义单价已选机构时使用该机构年级，含专升本', () {
    final options = gradeOptionsForCustomPricing('inst-sike', [_sike()]);
    expect(options.map((item) => item.label), contains('专升本'));
    expect(options.map((item) => item.value), contains('custom_1'));
  });

  test('自定义单价未选机构时仍用系统默认四档', () {
    final options = gradeOptionsForCustomPricing('', [_sike()]);
    expect(options.map((item) => item.label).toList(), ['初中', '高一', '高二', '高三']);
    expect(options.map((item) => item.value), isNot(contains('custom_1')));
  });

  test('当前自定义年级不在默认四档时仍保留，不回退成高一', () {
    final options = gradeOptionsKeepingCurrent(
      options: gradeOptionsForCustomPricing('', [_sike()]),
      currentGrade: 'custom_1',
      currentLabel: '专升本',
    );
    expect(options.first.value, 'custom_1');
    expect(options.first.label, '专升本');
  });

  testWidgets('学生档案自定义单价选私课机构后可选专升本', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buildStudentFormDialogForTest(
            institutions: [_sike()],
            existing: _customStudent(gradeLevel: 'senior_1'),
          ),
        ),
      ),
    );

    expect(find.text('自定义单价'), findsWidgets);
    expect(find.text('高一'), findsOneWidget);
    await tester.ensureVisible(find.text('高一'));
    await tester.tap(find.text('高一'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(DropdownMenuItem<String>, '专升本'), findsWidgets);
    expect(find.widgetWithText(DropdownMenuItem<String>, '初中'), findsWidgets);
    expect(find.widgetWithText(DropdownMenuItem<String>, '高二'), findsWidgets);
    expect(find.widgetWithText(DropdownMenuItem<String>, '高三'), findsWidgets);
  });

  testWidgets('已是专升本的自定义单价学生打开档案时仍显示专升本', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buildStudentFormDialogForTest(
            institutions: [_sike()],
            existing: _customStudent(gradeLevel: 'custom_1'),
          ),
        ),
      ),
    );

    expect(find.text('专升本'), findsOneWidget);
    expect(find.text('高一'), findsNothing);
    await tester.ensureVisible(find.text('专升本'));
    await tester.tap(find.text('专升本'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(DropdownMenuItem<String>, '专升本'), findsWidgets);
    expect(find.widgetWithText(DropdownMenuItem<String>, '高一'), findsWidgets);
  });
}
