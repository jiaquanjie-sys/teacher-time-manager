import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

const String aiAuthoredDir = '../../rule-packs/samples/ai-authored';

/// 只凭官方规则文档（docs/salary-rules/v1）制作的规则包（任务 14 验收）：
/// 按月超课时、固定周期奖励、第 N 节兑现的延迟奖励，都必须在用户模式下通过四道把关，
/// 粘贴后由软件分配本账号的 user.<随机> 编号。
void main() {
  final files = Directory(aiAuthoredDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttmrule'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  test('the three validation packages are present', () {
    expect(files.map((f) => f.uri.pathSegments.last), [
      'fixed-cycle-bonus.ttmrule',
      'monthly-overtime.ttmrule',
      'nth-lesson-reward.ttmrule',
    ]);
  });

  for (final f in files) {
    final name = f.uri.pathSegments.last;
    group(name, () {
      final text = f.readAsStringSync();

      for (final channel in ['authored', 'file']) {
        test('passes all four gates in user mode ($channel)', () {
          final report = runGates(text, {
            'mode': 'user',
            'channel': channel,
            'trial': {
              'stage': 'session',
              'input': {
                'lesson': {'type': 'regular', 'minutes': 60},
                'grade': {'key': 'senior_1'},
              },
            },
          });
          expect(report['accepted'], isTrue, reason: report['aiText'] as String?);
          final statuses = {
            for (final g in report['gates'] as List<Object?>)
              (g as Map<String, Object?>)['gate']: g['status'],
          };
          expect(statuses, {
            'format': 'passed',
            'tests': 'passed',
            'translation': 'passed',
            'trial': 'passed',
          });
        });
      }

      test('pasting assigns a fresh user id', () {
        final out = resolveImport(RulePackage.load(text),
            channel: 'authored',
            existing: const [],
            random: '0123456789abcdef0123456789abcdef');
        expect(out['action'], 'assigned');
        expect(out['packageId'], 'user.0123456789abcdef0123456789abcdef');
      });
    });
  }
}
