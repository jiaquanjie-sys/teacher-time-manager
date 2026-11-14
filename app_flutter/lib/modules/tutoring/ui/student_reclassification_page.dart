import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/salary_diff_view.dart';

String _message(Object error) => userErrorMessage(error);

/// 一次已确认的批量移动（供迁移助手等调用方核对）。
class StudentReclassificationResult {
  const StudentReclassificationResult(
      {required this.targetInstitutionId,
      required this.studentIds,
      required this.effectiveFrom,
      required this.frameworkMode});
  final String targetInstitutionId;
  final List<String> studentIds;
  final String effectiveFrom;
  final bool frameworkMode;
}

/// 打开「学生归类」页面（方案第十五节第七部分）。
/// - [sourceInstitutionId]：默认展开的机构；
/// - [studentIds]：预先勾选的学生（例如迁移助手中需要重新归类的议价学生，任务 11 的 needsReclassification）；
/// - [lockSelection]：只允许移动预先勾选的学生；
/// - [reason]：页面顶部的说明。
/// 返回本次打开期间确认的全部移动。
Future<List<StudentReclassificationResult>> showStudentReclassification(
  BuildContext context,
  Database db, {
  String? sourceInstitutionId,
  Set<String> studentIds = const {},
  bool lockSelection = false,
  String? reason,
  String title = '学生归类',
}) async {
  final results = await Navigator.of(context).push<List<StudentReclassificationResult>>(MaterialPageRoute(
    builder: (_) => StudentReclassificationPage(
      db: db,
      sourceInstitutionId: sourceInstitutionId,
      studentIds: studentIds,
      lockSelection: lockSelection,
      reason: reason,
      title: title,
    ),
  ));
  return results ?? const [];
}

class StudentReclassificationPage extends StatefulWidget {
  const StudentReclassificationPage({
    super.key,
    required this.db,
    this.sourceInstitutionId,
    this.studentIds = const {},
    this.lockSelection = false,
    this.reason,
    this.title = '学生归类',
    this.now,
  });

  final Database db;
  final String? sourceInstitutionId;
  final Set<String> studentIds;
  final bool lockSelection;
  final String? reason;
  final String title;
  final DateTime Function()? now;

  @override
  State<StudentReclassificationPage> createState() => _ReclassState();
}

class _ReclassState extends State<StudentReclassificationPage> {
  late final _service = StudentReclassificationService(widget.db, now: widget.now);
  late final Set<String> _selected = {...widget.studentIds};
  final _results = <StudentReclassificationResult>[];
  final _customDate = TextEditingController();
  final Map<String, String> _gradeMapping = {};
  String? _target;
  var _choice = ReclassEffectiveChoice.monthStart;
  bool _includeSettled = false;
  StudentReclassPlan? _plan;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _customDate.dispose();
    super.dispose();
  }

  void _changed() {
    _plan = null;
    _error = null;
  }

  void _preview() {
    try {
      final target = _target;
      if (target == null) throw const AppException('请选择目标机构');
      if (_selected.isEmpty) throw const AppException('请先勾选要移动的学生');
      final plan = _service.plan(
          studentIds: _selected.toList(),
          targetInstitutionId: target,
          effectiveFrom: _service.effectiveDate(_choice, custom: _customDate.text.trim()),
          gradeMapping: _gradeMapping,
          includeSettled: _includeSettled);
      setState(() {
        _plan = plan;
        _error = plan.studentIds.isEmpty ? '勾选的学生已经在目标机构' : null;
      });
    } catch (e) {
      setState(() {
        _plan = null;
        _error = _message(e);
      });
    }
  }

  void _apply() {
    final plan = _plan;
    if (plan == null) return;
    try {
      _service.apply(plan);
      final names = {for (final i in _service.institutions()) i.id: i.name};
      setState(() {
        _results.add(StudentReclassificationResult(
            targetInstitutionId: plan.targetInstitutionId,
            studentIds: plan.studentIds,
            effectiveFrom: plan.effectiveFrom,
            frameworkMode: plan.frameworkMode));
        _info = '已把 ${plan.studentIds.length} 名学生移到「${names[plan.targetInstitutionId]}」'
            '${plan.frameworkMode ? '，${plan.effectiveFrom} 起的课改记到新机构；联网同步后由服务器确认金额' : ''}';
        _selected.removeAll(plan.studentIds);
        _plan = null;
        _gradeMapping.clear();
        _error = null;
      });
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _showHistory(ReclassStudent s) => showDialog<void>(
        context: context,
        builder: (context) {
          final history = _service.history(s.id);
          return AlertDialog(
            title: Text('${s.name} · 归属历史'),
            content: SizedBox(
              width: 420,
              child: history.isEmpty
                  ? const Text('还没有已上的课。')
                  : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final h in history)
                        Text('${h.from}${h.to == h.from ? '' : ' ～ ${h.to}'}：${h.institutionName}（${h.lessons} 节）'),
                      const SizedBox(height: 8),
                      Text('课次归属以课次记录的机构为准；以前月份与已结算的课不随学生移动改变。',
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final institutions = _service.institutions();
    final byInstitution = _service.studentsByInstitution();
    final names = {for (final i in institutions) i.id: i.name};
    final supported = RulesInstitutionService.frameworkSupported;
    final target = institutions.where((i) => i.id == _target).firstOrNull;
    final students = {for (final list in byInstitution.values) for (final s in list) s.id: s};
    final missing = target == null
        ? const <String>[]
        : {
            for (final id in _selected)
              if (students[id] != null && !target.hasGrade(students[id]!.gradeLevel)) students[id]!.gradeLevel
          }.toList();
    final groups = [
      for (final i in institutions) (id: i.id as String?, name: i.name, rules: i.rules),
      if (byInstitution.containsKey(null)) (id: null, name: '未归属机构（议价学生）', rules: false),
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(List.of(_results));
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 340,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (widget.reason != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(widget.reason!)),
                  Text('按机构列出学生，勾选后批量移动到另一个机构；机构绑定的规则就是学生适用的规则。',
                      style: theme.textTheme.bodySmall),
                  for (final g in groups)
                    ExpansionTile(
                      key: PageStorageKey('reclass-${g.id}'),
                      initiallyExpanded: widget.sourceInstitutionId == null
                          ? g.id == groups.first.id || g.id == null
                          : g.id == widget.sourceInstitutionId,
                      title: Text('${g.name}（${byInstitution[g.id]?.length ?? 0}）'),
                      subtitle: Text(g.rules ? '按规则计薪' : (g.id == null ? '旧算法：按自定义时薪' : '旧算法')),
                      children: [
                        for (final s in byInstitution[g.id] ?? const <ReclassStudent>[])
                          CheckboxListTile(
                            key: ValueKey('reclass-student-${s.id}'),
                            dense: true,
                            value: _selected.contains(s.id),
                            onChanged: widget.lockSelection && !widget.studentIds.contains(s.id)
                                ? null
                                : (v) => setState(() {
                                      v == true ? _selected.add(s.id) : _selected.remove(s.id);
                                      _changed();
                                    }),
                            title: Text(s.name),
                            subtitle: Text([
                              gradeLevelLabels[s.gradeLevel] ??
                                  institutions.where((i) => i.id == s.institutionId).firstOrNull?.gradeLabel(s.gradeLevel) ??
                                  s.gradeLevel,
                              if (s.customHourlyRate != null) '自定义时薪 ¥${s.customHourlyRate}',
                            ].join(' · ')),
                            secondary: IconButton(
                                tooltip: '归属历史', icon: const Icon(Icons.history), onPressed: () => _showHistory(s)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!supported)
                    Card(
                      color: theme.colorScheme.secondaryContainer,
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('$rulesUnsupportedReason：按规则计薪的机构暂不能参与学生归类。'
                            '旧算法机构之间可以照常移动（沿用现有行为：只改学生的机构与年级）。'),
                      ),
                    ),
                  Text('已勾选 ${_selected.length} 名学生', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('reclass-target'),
                    initialValue: _target,
                    decoration: const InputDecoration(labelText: '移到机构', border: OutlineInputBorder()),
                    items: [
                      for (final i in institutions)
                        DropdownMenuItem(value: i.id, child: Text('${i.name}${i.rules ? '（规则）' : '（旧算法）'}')),
                    ],
                    onChanged: (v) => setState(() {
                      _target = v;
                      _gradeMapping.clear();
                      _changed();
                    }),
                  ),
                  if (target != null && missing.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('目标机构没有以下年级，请逐个选择对应的目标年级（不选不能移动）：', style: theme.textTheme.titleSmall),
                    for (final grade in missing)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('reclass-grade-$grade'),
                          initialValue: _gradeMapping[grade],
                          decoration: InputDecoration(
                              labelText: '原年级「${gradeLevelLabels[grade] ?? grade}」改为', border: const OutlineInputBorder()),
                          items: [
                            for (final g in target.grades) DropdownMenuItem(value: g.key, child: Text(g.label)),
                          ],
                          onChanged: (v) => setState(() {
                            if (v != null) _gradeMapping[grade] = v;
                            _changed();
                          }),
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  Text('从何时生效', style: theme.textTheme.titleSmall),
                  RadioGroup<ReclassEffectiveChoice>(
                    groupValue: _choice,
                    onChanged: (v) => setState(() {
                      _choice = v ?? _choice;
                      _changed();
                    }),
                    child: Column(children: [
                      const RadioListTile(
                          contentPadding: EdgeInsets.zero,
                          value: ReclassEffectiveChoice.monthStart,
                          title: Text('从本月 1 日起（默认）')),
                      const RadioListTile(
                          contentPadding: EdgeInsets.zero, value: ReclassEffectiveChoice.today, title: Text('从今天起')),
                      RadioListTile(
                        contentPadding: EdgeInsets.zero,
                        value: ReclassEffectiveChoice.custom,
                        title: const Text('指定日期（纠正以前月份的未结算课）'),
                        subtitle: _choice == ReclassEffectiveChoice.custom
                            ? TextField(
                                controller: _customDate,
                                decoration: const InputDecoration(hintText: 'YYYY-MM-DD', isDense: true),
                                onChanged: (_) => setState(_changed),
                              )
                            : null,
                      ),
                    ]),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _includeSettled,
                    onChanged: (v) => setState(() {
                      _includeSettled = v ?? false;
                      _changed();
                    }),
                    title: const Text('已结算的规则课也改记到新机构'),
                    subtitle: const Text('不改原账：服务器为这些课生成冲销与重记的待确认调整。旧算法已结算的课始终保留原机构。'),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                        key: const ValueKey('reclass-preview'), onPressed: _preview, child: const Text('预览差异')),
                  ),
                  if (_plan != null) ..._planView(context, _plan!, names),
                  if (_info != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_info!)),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _planView(BuildContext context, StudentReclassPlan plan, Map<String, String> names) {
    final theme = Theme.of(context);
    return [
      const Divider(height: 24),
      Text(
          plan.frameworkMode
              ? '${plan.effectiveFrom} 起的课改记到「${names[plan.targetInstitutionId]}」（${plan.moved.length} 节），'
                  '以前的课仍属于原机构；移动前先在资料副本上重算：'
              : '旧算法机构之间移动',
          style: theme.textTheme.titleSmall),
      for (final w in plan.warnings) Text('· $w'),
      if (plan.diff != null) ...[
        const SizedBox(height: 8),
        SalaryDiffView(diff: plan.diff!, institutionNames: names),
      ],
      if (plan.missingGrades.isNotEmpty)
        Text('还有年级没有映射：${plan.missingGrades.map((g) => gradeLevelLabels[g] ?? g).join('、')}',
            style: TextStyle(color: theme.colorScheme.error)),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
            key: const ValueKey('reclass-apply'),
            onPressed: plan.ready ? _apply : null,
            child: Text('确认移动 ${plan.studentIds.length} 名学生')),
      ),
    ];
  }
}
