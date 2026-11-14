import 'package:flutter/material.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_state_diff.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';

const _problemLabels = {
  'E_FIELD_MIGRATION': '自定义字段尚未迁移，相关的课暂停计算',
  'E_GROUP_LINE_DUPLICATE': '组内机构的同名期间明细改由计薪组统一发放',
  'E_MEMBERSHIP_CONFLICT': '同一机构同一天有两条计薪组成员记录',
  'E_RULE_UNAVAILABLE': '规则版本未下载或校验失败',
};

/// 副本试算前后的差异：逐课金额与所属机构、机构级与计薪组级期间明细（第十二节、第十五节第七部分）。
class SalaryDiffView extends StatelessWidget {
  const SalaryDiffView({super.key, required this.diff, this.institutionNames = const {}});

  final SalaryStateDiff diff;
  final Map<String, String> institutionNames;

  String _inst(String? id) => id == null ? '—' : institutionNames[id] ?? id;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final groupLines = diff.periods.where((p) => p.group).toList();
    final institutionLines = diff.periods.where((p) => !p.group).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(diff.isEmpty ? '已记课次与期间汇总的金额不变。' : '副本上重算后，合计变化 ${formatFen(diff.deltaFen)}：',
            style: theme.textTheme.titleSmall),
        for (final d in diff.sessions.take(60))
          Text('${d.date} ${d.student}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
              '${d.beforeInstitution != d.afterInstitution ? '（${_inst(d.beforeInstitution)} → ${_inst(d.afterInstitution)}）' : ''}'
              '${d.settled ? '（已结算，不自动改变，将生成待确认调整）' : ''}'),
        if (diff.sessions.length > 60) Text('……另有 ${diff.sessions.length - 60} 节'),
        if (institutionLines.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('机构期间明细', style: theme.textTheme.labelLarge),
          for (final d in institutionLines)
            Text('${d.periodKey} ${d.scopeName} ${d.label}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                '${d.locked ? '（已锁定，不自动改变，将生成待确认调整）' : ''}'),
        ],
        if (groupLines.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('计薪组期间明细（组级金额）', style: theme.textTheme.labelLarge),
          for (final d in groupLines)
            Text('${d.periodKey} ${d.scopeName} ${d.label}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                '${d.locked ? '（已锁定，不重新分组，将生成待确认调整）' : ''}'),
        ],
        for (final code in {for (final p in diff.problems) p['code']})
          Text('注意：${_problemLabels[code] ?? code}', style: TextStyle(color: theme.colorScheme.error)),
        if (diff.frozenCount > 0)
          Text('已结算、已锁定的金额不会被改写，服务器复算后会给出待确认的调整记录。', style: muted),
        Text('金额为本机预览，联网同步后以服务器复算结果为准。', style: muted),
      ],
    );
  }
}

/// 展示差异并请用户确认；返回是否确认。
Future<bool> confirmSalaryDiff(BuildContext context,
    {required String title,
    required SalaryStateDiff diff,
    List<String> header = const [],
    Map<String, String> institutionNames = const {},
    String confirmLabel = '确认'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final h in header) Text(h),
              if (header.isNotEmpty) const SizedBox(height: 8),
              SalaryDiffView(diff: diff, institutionNames: institutionNames),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('返回修改')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(confirmLabel)),
      ],
    ),
  );
  return ok == true;
}
