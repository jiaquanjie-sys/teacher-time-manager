import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

const _monthReplacePackage = '''
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "fixture.custom.hourly.month",
  "name": "月薪替换测试",
  "version": "1.0.0",
  "source": "user",
  "parameters": [
    { "key": "grades", "label": "年级基础时薪表", "type": "grade_columns",
      "columns": [ { "key": "baseHourly", "label": "基础时薪", "type": "money", "min": 0 } ],
      "default": { "senior_1": { "baseHourly": 95 } } },
    { "key": "tierAdd", "label": "档位加价", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money", "min": 0 } ],
      "default": [ { "from": 50, "add": 5 } ] },
    { "key": "trialUnits", "label": "试听折算课时", "type": "number", "min": 0, "default": 0.33 },
    { "key": "regularNoShowRate", "label": "正式课鸽子课比例", "type": "percent", "default": 50 }
  ],
  "definitions": {
    "itemRegular": { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
    "regularBaseAmount": { "sum": [ { "var": "period.lessons" }, { "ref": "itemRegular" },
      { "*": [ { "var": "item.lesson.hours" }, { "lookup": [ "grades", { "var": "item.grade.key" }, "baseHourly" ] } ] } ] },
    "regularHours": { "sum": [ { "var": "period.lessons" }, { "ref": "itemRegular" }, { "var": "item.lesson.hours" } ] },
    "regularMonthAmount": { "+": [ { "ref": "regularBaseAmount" }, { "tiered": [ { "ref": "regularHours" }, { "param": "tierAdd" }, "excess_only" ] } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课",
      "amount": { "*": [ { "lookup": [ "grades", { "var": "grade.key" }, "baseHourly" ] }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课",
      "amount": { "*": [ { "lookup": [ "grades", { "var": "grade.key" }, "baseHourly" ] }, { "param": "trialUnits" } ] } },
    "noShow": { "lineId": "no_show", "line": "鸽子课",
      "amount": { "case": [ { "var": "lesson.type" }, "regular",
        { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "regularNoShowRate" }, 100 ] } ] }, 0 ] } }
  },
  "period": {
    "lines": [ { "lineId": "regular_month", "line": "正式课月薪（含档位）", "mode": "replace",
      "settlement": "lock_on_settle", "amount": { "ref": "regularMonthAmount" }, "detail": { "ref": "regularHours" } } ],
    "replaces": [ { "sessionLineIds": [ "regular" ], "when": { "ref": "itemRegular" } } ]
  }
}
''';

void main() {
  final root = findRepoRoot()!;
  String official(String id) =>
      File(p.join(root.path, 'rule-packs', 'official', '$id.ttmrule')).readAsStringSync();

  SalaryState price({
    required String packageId,
    required String packageText,
    String params = '{}',
    required List<Map<String, Object?>> students,
    required List<Map<String, Object?>> sessions,
  }) {
    return computeSalaryState(
      _state(packageId: packageId, params: params, students: students, sessions: sessions),
      packageText: (_) => packageText,
      asOf: '2026-11-20',
    );
  }

  Map<String, Object?> sessionOf(SalaryState state, String id) =>
      state.sessions.firstWhere((row) => row['sessionId'] == id);

  int lineFen(SalaryState state, String id, String lineId) {
    final line = (sessionOf(state, id)['lines'] as List)
        .cast<Map<String, Object?>>()
        .firstWhere((row) => row['lineId'] == lineId);
    return line['amountFen'] as int;
  }

  test('文小星正式课、试听和鸽子课改按自定义时薪，超课时仍按原规则', () {
    final state = price(
      packageId: 'official.wenxiaoxing-parttime',
      packageText: official('official.wenxiaoxing-parttime'),
      students: [
        _student('plain', custom: null),
        _student('custom', custom: 120),
      ],
      sessions: [
        _lesson('p1', 'plain', '2026-11-02T02:00:00.000Z', 60),
        _lesson('c1', 'custom', '2026-11-03T02:00:00.000Z', 60),
        _lesson('c2', 'custom', '2026-11-04T02:00:00.000Z', 60, trial: true),
        _lesson('c3', 'custom', '2026-11-05T02:00:00.000Z', 60, noShow: true),
        _lesson('c4', 'custom', '2026-11-06T02:00:00.000Z', 3000),
      ],
    );
    expect(state.blocked, isEmpty);
    expect(lineFen(state, 'p1', 'regular'), 9000);
    expect(lineFen(state, 'c1', 'regular'), 12000);
    expect(lineFen(state, 'c2', 'trial'), 4000);
    expect(lineFen(state, 'c3', 'no_show'), 6000);
    final overtime = (state.periods.single['lines'] as List)
        .cast<Map<String, Object?>>()
        .firstWhere((line) => line['lineId'] == 'overtime_bonus');
    // 普通 1 小时 + 自定义正式课 1+50 小时 = 52 小时，鸽子课和试听不计入：(52-50)*10 = 20
    expect(overtime['amountFen'], 2000);
  });

  test('睿学保留累计加价，试听改按自定义时薪三分之一，转化奖励仍按年级时薪', () {
    final state = price(
      packageId: 'official.ruixue',
      packageText: official('official.ruixue'),
      students: [_student('custom', custom: 120, grade: 'custom_3')],
      sessions: [
        _lesson('r1', 'custom', '2026-11-02T02:00:00.000Z', 1200, grade: 'custom_3'),
        _lesson('r2', 'custom', '2026-11-03T02:00:00.000Z', 60, grade: 'custom_3'),
        _lesson('r3', 'custom', '2026-11-04T02:00:00.000Z', 60, grade: 'custom_3', trial: true),
        _lesson('r4', 'custom', '2026-11-05T02:00:00.000Z', 90, grade: 'custom_3', rewardHours: '1.5'),
      ],
    );
    expect(state.blocked, isEmpty);
    expect(lineFen(state, 'r1', 'regular'), 240000);
    expect(lineFen(state, 'r2', 'regular'), 13500);
    expect(lineFen(state, 'r3', 'trial'), 4000);
    expect(lineFen(state, 'r4', 'conversion_reward'), 13500);
  });

  test('年级时薪包已经读取自定义时薪时保持原结果', () {
    final state = price(
      packageId: 'official.grade-hourly',
      packageText: official('official.grade-hourly'),
      students: [_student('custom', custom: 150)],
      sessions: [_lesson('g1', 'custom', '2026-11-02T02:00:00.000Z', 120)],
    );
    expect(state.blocked, isEmpty);
    expect(lineFen(state, 'g1', 'regular'), 30000);
  });

  test('月薪替换规则按自定义时薪重算基础课时，档位加价仍保留', () {
    final state = price(
      packageId: 'fixture.custom.hourly.month',
      packageText: _monthReplacePackage,
      students: [
        _student('plain', custom: null),
        _student('custom', custom: 120),
      ],
      sessions: [
        _lesson('m1', 'plain', '2026-11-02T02:00:00.000Z', 60),
        _lesson('m2', 'custom', '2026-11-03T02:00:00.000Z', 60),
        _lesson('m3', 'custom', '2026-11-04T02:00:00.000Z', 60, trial: true),
      ],
    );
    expect(state.blocked, isEmpty, reason: jsonEncode(state.blocked));
    expect(lineFen(state, 'm2', 'regular'), 12000);
    expect(lineFen(state, 'm3', 'trial'), 4000);
    expect(
      (sessionOf(state, 'm2')['lines'] as List)
          .cast<Map<String, Object?>>()
          .single['replaced'],
      isTrue,
    );
    final month = (state.periods.single['lines'] as List)
        .cast<Map<String, Object?>>()
        .single;
    expect(month['lineId'], 'regular_month');
    expect(month['amountFen'], 21500);
  });
}

Map<String, Object?> _student(String id, {double? custom, String grade = 'senior_1'}) => {
      'id': id,
      'institution_id': 'inst-r',
      'grade_level': grade,
      'custom_hourly_rate': custom,
    };

Map<String, Object?> _lesson(
  String id,
  String studentId,
  String utc,
  int minutes, {
  String grade = 'senior_1',
  bool trial = false,
  bool noShow = false,
  String? rewardHours,
}) =>
    {
      'id': id,
      'class_id': studentId,
      'scheduled_at': utc,
      'actual_start': utc,
      'status': 'completed',
      'duration_minutes': minutes,
      'lesson_type': trial ? 'trial' : 'regular',
      'notes': rewardHours == null ? '' : '试听转化奖励｜$rewardHours',
      'completion_snapshot': jsonEncode({
        'gradeLevel': grade,
        if (noShow) 'attendance': 'no_show',
      }),
      'trial_kind': trial ? 'new_sign' : null,
      'institution_id': 'inst-r',
      'pricing_order_key': '$utc|000000|$id',
      'occurrence_timezone': 'Asia/Shanghai',
      'occurrence_local_date': utc.substring(0, 10),
    };

Map<String, Object?> _state({
  required String packageId,
  required String params,
  required List<Map<String, Object?>> students,
  required List<Map<String, Object?>> sessions,
}) {
  const t = '2026-11-01T00:00:00.000Z';
  return {
    'preferences': {'timezone': 'Asia/Shanghai'},
    'institutions': [
      {'id': 'inst-r', 'calc_mode': 'rules', 'calculation_group_id': null}
    ],
    'students': students,
    'gradeRates': [
      for (final grade in {'senior_1', 'custom_3'})
        {'institution_id': 'inst-r', 'grade_level': grade, 'grade_label': grade}
    ],
    'sessions': sessions,
    'revisions': [
      {
        'id': 'r1',
        'institution_id': 'inst-r',
        'package_id': packageId,
        'version': '1.0.0',
        'package_source': 'user',
        'content_hash': '0' * 64,
        'params_snapshot': params,
        'reason': '',
        'created_at': t,
      }
    ],
    'events': [
      for (final stage in ['session', 'obligation', 'period'])
        {
          'id': 'e-$stage',
          'institution_id': 'inst-r',
          'stage': stage,
          'kind': 'apply',
          'revision_id': 'r1',
          'effective_from': '2026-11-01',
          'effective_timezone': 'Asia/Shanghai',
          'supersedes_event_id': null,
          'reason': '',
          'created_at': t,
        }
    ],
  };
}
