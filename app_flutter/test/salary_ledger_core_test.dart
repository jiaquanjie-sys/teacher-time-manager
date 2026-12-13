import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 与服务端 server/test/salary-ledger.test.mjs 读取同一份共享样例：两端结果哈希必须逐字相同。
void main() {
  final root = findRepoRoot();
  final dir = root == null
      ? null
      : Directory(p.join(root.path, 'server', 'test', 'fixtures', 'salary-ledger'));

  test('a group membership stops after the decision month', () {
    final index = SalaryMembershipIndex([
      {
        'id': 'm',
        'institution_id': 'inst',
        'group_id': 'g',
        'action': 'join',
        'effective_from': '2026-11-01',
      },
      {
        'id': 'late',
        'institution_id': 'inst',
        'group_id': 'g',
        'action': 'join',
        'effective_from': '2026-12-07',
      },
    ], {
      'inst': {'calculation_group_id': 'g'},
    });
    expect(index.resolve('inst', '2026-12-31').groupId, 'g');
    expect(index.resolve('inst', '2026-12-20').groupId, 'g');
    expect(index.resolve('inst', '2027-01-01').groupId, isNull);
  });

  test('the client core reproduces the server hashes on every shared scenario', () {
    final fixture = jsonDecode(File(p.join(dir!.path, 'scenarios.json')).readAsStringSync())
        as Map<String, Object?>;
    final files = (fixture['packages'] as Map).cast<String, String>();
    final texts = {
      for (final e in files.entries)
        e.key: File(p.join(dir.path, e.value)).readAsStringSync()
    };
    String hashOf(String text) =>
        ((localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash'])
            as String;
    final scenarios = (fixture['scenarios'] as List).cast<Map<String, Object?>>();
    expect(scenarios, hasLength(9));
    for (final scenario in scenarios) {
      final state = Map<String, Object?>.from(scenario['state'] as Map);
      for (final key in ['revisions', 'groupRevisions']) {
        if (state[key] == null) continue;
        state[key] = [
          for (final r in (state[key] as List).cast<Map<String, Object?>>())
            {
              ...r,
              if ((r['content_hash'] as String).startsWith('@'))
                'content_hash': texts.containsKey(r['package_id'])
                    ? hashOf(texts[r['package_id']]!)
                    : '0' * 64,
            }
        ];
      }
      final result = computeSalaryState(_deep(state) as Map<String, Object?>,
          packageText: (revision) => texts[revision['package_id']],
          asOf: (scenario['options'] as Map?)?['asOf'] as String?);
      expect(_summarize(result), scenario['expect'], reason: scenario['name'] as String);
      // 回退样例：回退事件的类型与原因与服务端逐字相同（D18：保留 retained，改回 reversed）。
      if (scenario == scenarios[6]) {
        expect([
          for (final e in result.obligationEvents)
            if ((e['id'] as String).contains(':rollback:')) [e['event_type'], e['reason'], e['trigger_event_id']]
        ], [
          ['retained', '回退到旧算法：按选择保留已结算的兑现', 'lesson:s1'],
          ['reversed', '回退到旧算法', 'lesson:s2'],
        ]);
      }
    }
  }, skip: dir == null || !dir.existsSync() ? '仓库外没有 server/test/fixtures' : false);

  test('order keys keep the saved logical clock only while time and id still match', () {
    final row = {
      'id': 's1',
      'scheduled_at': '2026-11-03T10:00:00+08:00',
      'actual_start': null,
      'pricing_order_key': '2026-11-03T02:00:00.000Z|000002|s1',
    };
    final key = effectiveSalaryOrderKey(row)!;
    expect([key.utc, key.clock, key.fresh], ['2026-11-03T02:00:00.000Z', 2, true]);
    final moved = effectiveSalaryOrderKey({...row, 'actual_start': '2026-11-03T03:00:00.000Z'})!;
    expect([moved.text, moved.fresh], ['2026-11-03T03:00:00.000Z|000000|s1', false]);
    expect(effectiveSalaryOrderKey({...row, 'scheduled_at': '2026-11-03 10:00'}), isNull);
    expect(salaryLocalParts('2026-11-30T17:30:00.000Z', 'Asia/Shanghai'),
        (date: '2026-12-01', time: '01:30'));
    expect(salaryDecimal(95.15), Rational.tryParseDecimal('95.15'));
    expect(salaryDecimal(120.0), Rational.fromInt(120));
    expect(salaryDecimal(1e-7), isNull);
    // 冻结的本地开始时间：键仍有效时沿用，时间被改过（键失效）时重新推导。
    final frozen = {
      ...row,
      'occurrence_timezone': 'Asia/Shanghai',
      'occurrence_local_date': '2026-11-03',
      'occurrence_local_time': '10:30',
    };
    expect(frozenSalaryOccurrence(frozen, 'UTC')!.time, '10:30');
    expect(
        frozenSalaryOccurrence(
                {...frozen, 'actual_start': '2026-11-03T03:00:00.000Z'}, 'UTC')!
            .time,
        '11:00');
  });
}

Object? _deep(Object? v) => v is Map
    ? {for (final e in v.entries) e.key as String: _deep(e.value)}
    : v is List
        ? [for (final x in v) _deep(x)]
        : v;

Map<String, Object?> _summarize(SalaryState r) => {
      'resultHash': r.resultHash,
      'sessions': {
        for (final s in r.sessions)
          s['sessionId'] as String: {
            'totalFen': s['totalFen'],
            'revisionId': s['revisionId'],
            'periodKey': s['periodKey'],
            'lines': [
              for (final l in (s['lines'] as List).cast<Map<String, Object?>>())
                [l['lineId'], l['amountFen'], l['replaced']]
            ],
            'outputHash': s['outputHash'],
          }
      },
      'redemptions': {
        for (final x in r.redemptions)
          x['sourceId'] as String: {
            'totalFen': x['totalFen'],
            'revisionId': x['revisionId'],
            'outputHash': x['outputHash'],
            'settlement': x['settlement'],
          }
      },
      'periods': [
        for (final x in r.periods)
          {
            'scope': x['scope'],
            'scopeId': x['scopeId'],
            'periodKey': x['periodKey'],
            'revisionId': x['revisionId'],
            'lines': [
              for (final l in (x['lines'] as List).cast<Map<String, Object?>>())
                [l['lineId'], l['amountFen']]
            ],
            'outputHash': x['outputHash'],
          }
      ],
      'problems': ([
        for (final p in r.problems)
          jsonEncode([
            p['scope'],
            p['code'],
            p['scopeId'] ?? p['institutionId'],
            p['periodKey'] ?? p['sessionId'],
          ])
      ]..sort())
          .map(jsonDecode)
          .toList(),
      'obligations': [
        for (final o in r.obligations)
          [o['id'], o['status'], o['remaining'], o['pricing_context']]
      ],
      'obligationEvents': [
        for (final e in r.obligationEvents) [e['id'], e['event_type']]
      ],
      'frozen': r.frozen,
      'blocked': [
        for (final b in r.blocked) [b['sessionId'], b['code']]
      ],
    };
