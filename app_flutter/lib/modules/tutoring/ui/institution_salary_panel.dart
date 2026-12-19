import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/builtin_institutions.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_deletion.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/ai_rule_authoring_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_share_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_submission_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/salary_groups_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_reclassification_page.dart';

class InstitutionSalaryPanel extends StatefulWidget {
  const InstitutionSalaryPanel({
    super.key,
    required this.service,
    required this.institutions,
    required this.onChanged,
    this.writable = true,
  });

  final TutoringService service;
  final List<SalaryInstitution> institutions;
  final VoidCallback onChanged;
  final bool writable;

  @override
  State<InstitutionSalaryPanel> createState() => _InstitutionSalaryPanelState();
}

class _InstitutionSalaryPanelState extends State<InstitutionSalaryPanel> {
  String? _editingId;
  final _name = TextEditingController();
  final _teacher = TextEditingController();
  final _trialYearMonth = TextEditingController();
  var _ruleKind = InstitutionSalaryRuleKind.gradeHourly;
  var _overtimeEnabled = false;
  final _overtimePerHour = TextEditingController(text: '0');
  final _quota = TextEditingController();
  var _scope = 'excess_only';
  var _complexEnabled = false;
  final _taskHours = TextEditingController();
  final List<_GradeRateDraft> _rates = [];
  final List<_BaseTierDraft> _baseTiers = [];
  final List<_LadderTierDraft> _ladderTiers = [];
  final List<_GradeLadderDraft> _gradeLadders = [];
  var _lessonDurationPresets = List<int>.from(kDefaultLessonDurationPresets);
  StudentHourBonusRule? _studentHourBonusRule;
  String? _error;

  InstitutionSalaryRuleCapabilities get _caps => _ruleKind.capabilities;
  bool get _isCreating => _editingId != null && _editingId!.isEmpty;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _trialYearMonth.text =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _name.dispose();
    _teacher.dispose();
    _trialYearMonth.dispose();
    _overtimePerHour.dispose();
    _quota.dispose();
    _taskHours.dispose();
    super.dispose();
  }

  void _beginCreate() {
    setState(() {
      _editingId = '';
      _name.text = '';
      _teacher.text = '';
      _ruleKind = InstitutionSalaryRuleKind.gradeHourly;
      _applyRuleKindDefaults(_ruleKind);
      _lessonDurationPresets = List<int>.from(kDefaultLessonDurationPresets);
      _error = null;
    });
  }

  void _beginEdit(SalaryInstitution institution) {
    setState(() {
      _editingId = institution.id;
      _name.text = institution.name;
      _teacher.text = institution.teacherName;
      _ruleKind = parseInstitutionSalaryRuleKind(institution.salaryRuleKind);
      _overtimeEnabled = institution.overtimeBonusEnabled;
      _overtimePerHour.text = '${institution.overtimeBonusPerHour}';
      _quota.text = institution.monthlyHourQuota?.toString() ?? '';
      _scope = institution.overtimeBonusScope;
      _complexEnabled = institution.complexSalaryRule?.enabled ?? false;
      _taskHours.text =
          institution.complexSalaryRule?.taskHours.toString() ?? '50';
      _lessonDurationPresets =
          resolveLessonDurationPresets(institution.lessonDurationPresets);
      _studentHourBonusRule = institution.studentHourBonusRule;
      _rates
        ..clear()
        ..addAll(institution.gradeRates.map(_GradeRateDraft.fromModel));
      final rule = institution.complexSalaryRule;
      if (rule == null) {
        _fillComplexDefaults();
      } else {
        _baseTiers
          ..clear()
          ..addAll(rule.baseTiers.map(_BaseTierDraft.fromModel));
        _ladderTiers
          ..clear()
          ..addAll(rule.ladderTiers.map(_LadderTierDraft.fromModel));
        _gradeLadders
          ..clear()
          ..addAll(
            rule.gradeRates.map(
              (row) => _GradeLadderDraft.fromModel(row, _ladderTiers.length),
            ),
          );
      }
      if (_ruleKind == InstitutionSalaryRuleKind.studentHourBonus &&
          _studentHourBonusRule == null) {
        _studentHourBonusRule = defaultRuixueStudentHourBonusRule();
      }
      _error = null;
    });
  }

  void _applyRuleKindDefaults(InstitutionSalaryRuleKind kind) {
    _overtimeEnabled = false;
    _overtimePerHour.text = '0';
    _quota.text = '';
    _scope = 'excess_only';
    _complexEnabled = false;
    _taskHours.text = '50';
    _rates.clear();
    _studentHourBonusRule = null;
    switch (kind) {
      case InstitutionSalaryRuleKind.gradeHourly:
        _rates.addAll(
          defaultGradeRatesFromLegacy().map(_GradeRateDraft.fromModel),
        );
        _fillComplexDefaults();
        break;
      case InstitutionSalaryRuleKind.parttimeFulltime:
        _rates.addAll(
          defaultGradeRatesFromLegacy().map(_GradeRateDraft.fromModel),
        );
        _fillComplexDefaults();
        // 默认兼职：不强制开启全职
        _complexEnabled = false;
        break;
      case InstitutionSalaryRuleKind.studentHourBonus:
        _studentHourBonusRule = defaultRuixueStudentHourBonusRule();
        _fillComplexDefaults();
        break;
    }
  }

  void _onRuleKindChanged(InstitutionSalaryRuleKind? value) {
    if (value == null || value == _ruleKind) return;
    setState(() {
      _ruleKind = value;
      _applyRuleKindDefaults(value);
    });
  }

  void _cancel() {
    setState(() {
      _editingId = null;
      _error = null;
    });
  }

  void _fillComplexDefaults() {
    final rule = defaultComplexSalaryRule();
    _baseTiers
      ..clear()
      ..addAll(rule.baseTiers.map(_BaseTierDraft.fromModel));
    _ladderTiers
      ..clear()
      ..addAll(rule.ladderTiers.map(_LadderTierDraft.fromModel));
    _gradeLadders
      ..clear()
      ..addAll(
        rule.gradeRates.map(
          (row) => _GradeLadderDraft.fromModel(row, _ladderTiers.length),
        ),
      );
    if (_taskHours.text.trim().isEmpty) {
      _taskHours.text = '${rule.taskHours}';
    }
  }

  void _ensureGradeRateLengths() {
    for (final row in _gradeLadders) {
      while (row.rates.length < _ladderTiers.length) {
        row.rates.add(TextEditingController(text: '0'));
      }
      while (row.rates.length > _ladderTiers.length) {
        row.rates.removeLast().dispose();
      }
    }
  }

  Future<void> _save() async {
    try {
      final rates = <InstitutionGradeRate>[];
      for (var i = 0; i < _rates.length; i++) {
        final draft = _rates[i];
        rates.add(
          InstitutionGradeRate(
            gradeLevel: draft.gradeLevel.text.trim().isEmpty
                ? 'grade_${i + 1}'
                : draft.gradeLevel.text.trim(),
            gradeLabel: draft.gradeLabel.text.trim(),
            hourlyRate: double.tryParse(draft.hourlyRate.text) ?? 0,
            trialRate: double.tryParse(draft.trialRate.text) ?? 0,
            conversionRewardHours:
                double.tryParse(draft.conversionRewardHours.text) ?? 0,
            sortOrder: i + 1,
            billingGradeLevel: draft.billingGradeLevel,
          ),
        );
      }
      final complexRule = _caps.showFulltimeToggle
          ? ComplexSalaryRule(
              enabled: _complexEnabled,
              taskHours: double.tryParse(_taskHours.text.trim()) ?? 0,
              baseTiers: [
                for (final row in _baseTiers)
                  ComplexSalaryBaseTier(
                    ratioMin: double.tryParse(row.ratioMin.text.trim()) ?? 0,
                    ratioMax: double.tryParse(row.ratioMax.text.trim()) ?? 0,
                    baseSalary:
                        double.tryParse(row.baseSalary.text.trim()) ?? 0,
                  ),
              ],
              ladderTiers: [
                for (final row in _ladderTiers)
                  ComplexSalaryLadderTier(
                    fromHour: double.tryParse(row.fromHour.text.trim()) ?? 0,
                    toHour: row.toHour.text.trim().isEmpty
                        ? null
                        : double.tryParse(row.toHour.text.trim()),
                    hourlyRate:
                        double.tryParse(row.hourlyRate.text.trim()) ?? 0,
                  ),
              ],
              gradeRates: [
                for (final row in _gradeLadders)
                  ComplexSalaryGradeRate(
                    gradeLevel: row.gradeLevel.text.trim().isEmpty
                        ? 'grade_${_gradeLadders.indexOf(row) + 1}'
                        : row.gradeLevel.text.trim(),
                    gradeLabel: row.gradeLabel.text.trim(),
                    countsAsSenior: row.countsAsSenior,
                    rates: [
                      for (final rate in row.rates)
                        double.tryParse(rate.text.trim()) ?? 0,
                    ],
                  ),
              ],
            )
          : null;
      widget.service.upsertInstitution(
        id: (_editingId == null || _editingId!.isEmpty) ? null : _editingId,
        name: _name.text,
        teacherName: _teacher.text,
        salaryRuleKind: _ruleKind,
        overtimeBonusEnabled: _overtimeEnabled,
        overtimeBonusPerHour: double.tryParse(_overtimePerHour.text) ?? 0,
        overtimeBonusScope: _scope,
        monthlyHourQuota: _quota.text.trim().isEmpty
            ? null
            : double.tryParse(_quota.text.trim()),
        complexSalaryRule: complexRule,
        studentHourBonusRule: _studentHourBonusRule,
        lessonDurationPresets: _lessonDurationPresets,
        gradeRates: rates,
      );
      _cancel();
      widget.onChanged();
    } catch (error) {
      setState(
          () => _error = userErrorMessage(error));
    }
  }

  Future<Map<String, dynamic>> _finishInstitutionDeletion(
      CloudClient client, String institutionId) async {
    var result = await client.request('POST', '/v1/institution-deletions', {
      'institutionId': institutionId,
    });
    for (var step = 0; step < 6; step++) {
      final state = result['state'];
      if (state == 'completed' || state == 'cancelled' || state == 'failed') {
        return result;
      }
      result = await client.request('POST', '/v1/institution-deletions', {
        'action': 'advance',
        'institutionId': institutionId,
      });
    }
    return result;
  }

  String _deletionStateLabel(String state) => switch (state) {
        'locked' => '已锁定',
        'verifying' => '核对中',
        'converting' => '转换中',
        'completed' => '已完成',
        'cancelled' => '已取消',
        'pending' => '待处理',
        _ => state,
      };

  Future<void> _delete(SalaryInstitution institution) async {
    final code = institution.publicCode.trim().isEmpty
        ? '尚未分配编号'
        : institution.publicCode.trim();
    final blockers = InstitutionDeletion.blockers(widget.service.repo.db, institution.id);
    final blockerText = blockers.isEmpty ? '' : '\n\n待办：\n${blockers.join('\n')}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除机构'),
        content: Text(
          '编号 $code\n名称 ${institution.name}\n实例 ${institution.id}\n\n'
          '删除只作用于这个实例，同名机构和其他账号不受影响。'
          '完成后历史课程和未结算薪资仍保留，显示为「已删除机构」。'
          '自由备注保持原样。\n\n'
          '将向服务器提交并做到完成。没有未处理事项时，这个机构会显示为「已删除机构」。'
          '$blockerText',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('关闭')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('提交删除')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final client = CloudAccountScope.clientOf(context);
    if (client == null || client.token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请登录并联网后再提交删除任务')),
      );
      return;
    }
    try {
      final result = await _finishInstitutionDeletion(client, institution.id);
      if (!mounted) return;
      final refresh = CloudAccountScope.syncNowOf(context);
      if (refresh != null) {
        try {
          await refresh();
        } catch (_) {}
      }
      if (!mounted) return;
      final state = result['state'] as String? ?? '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state == 'completed'
              ? '这个机构已删除。历史课程和未结算薪资仍保留，显示为「已删除机构」。'
              : '删除尚未完成，状态：${_deletionStateLabel(state)}'),
        ),
      );
      widget.onChanged();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error))),
      );
    }
  }

  Future<void> _createRules({required bool official}) async {
    final id = await showRulesInstitutionCreateDialog(
        context, widget.service.repo.db,
        official: official);
    if (id != null) widget.onChanged();
  }

  Future<void> _openRules(SalaryInstitution institution) async {
    await showRulesInstitutionSettings(
        context, widget.service.repo.db, institution.id);
    widget.onChanged();
  }

  String _rulesSubtitle(SalaryInstitution institution) {
    final service = RulesInstitutionService(widget.service.repo.db);
    final binding = service.binding(institution.id);
    if (binding == null) return '按规则计薪';
    final cache = officialRuleCache;
    final offer = cache is OfficialRulePackCache
        ? service
            .updateOffers(cache.readCatalog(), cache.readAssignments())
            .where((o) => o.binding.institutionId == institution.id)
            .firstOrNull
        : null;
    return [
      binding.sourceLabel,
      if (!binding.available) '规则未就绪，暂停编辑课次',
      if (offer != null)
        '有新版本 ${offer.entry.version}（${offer.required ? '必须更新，确认前暂停记课' : '可选更新'}）',
    ].join(' · ');
  }

  String _institutionSubtitle(SalaryInstitution institution) {
    if (institution.rulesMode) return _rulesSubtitle(institution);
    final kind = parseInstitutionSalaryRuleKind(institution.salaryRuleKind);
    final migration = institutionMigrationLabels(widget.service.repo.db,
        compatibilityEnded: legacyCompatibilityEnded?.call() == true)[institution.id];
    final parts = <String>[if (migration != null) migration, kind.displayName];
    for (final item in institution.gradeRates) {
      parts.add('${item.gradeLabel} ¥${item.hourlyRate}/h');
    }
    final bonus = institution.studentHourBonusRule;
    if (kind == InstitutionSalaryRuleKind.studentHourBonus && bonus != null) {
      parts.add(formatStudentHourBonusRuleSummary(bonus));
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final rulesSupported = RulesInstitutionService.frameworkSupported;
    final trials = widget.service.loadInstitutionComplexSalaryTrials(
      _trialYearMonth.text.trim().isEmpty ? null : _trialYearMonth.text.trim(),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('机构薪资档位', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Tooltip(
                      message: rulesSupported ? '' : rulesUnsupportedReason,
                      child: TextButton.icon(
                        onPressed: widget.writable && rulesSupported
                            ? () => _createRules(official: true)
                            : null,
                        icon: const Icon(Icons.verified_outlined),
                        label: const Text('加入官方机构'),
                      ),
                    ),
                    Tooltip(
                      message: rulesSupported ? '' : rulesUnsupportedReason,
                      child: TextButton.icon(
                        onPressed: widget.writable && rulesSupported
                            ? () => _createRules(official: false)
                            : null,
                        icon: const Icon(Icons.rule),
                        label: const Text('新建规则机构'),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.writable
                          ? () async {
                        final id = await showAiRuleAuthoringDialog(
                            context, widget.service.repo.db);
                        if (id != null) widget.onChanged();
                      }
                          : null,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('用 AI 制作规则'),
                    ),
                    Tooltip(
                      message: rulesSupported ? '' : rulesUnsupportedReason,
                      child: TextButton.icon(
                        onPressed: widget.writable && rulesSupported
                            ? () async {
                                await showRuleShareCenter(
                                    context, widget.service.repo.db);
                                widget.onChanged();
                              }
                            : null,
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('规则包分享'),
                      ),
                    ),
                    Tooltip(
                      message: rulesSupported ? '' : rulesUnsupportedReason,
                      child: TextButton.icon(
                        onPressed: widget.writable && rulesSupported
                            ? () async {
                                await showRuleSubmissionCenter(
                                    context, widget.service.repo.db);
                                widget.onChanged();
                              }
                            : null,
                        icon: const Icon(Icons.outbox_outlined),
                        label: const Text('投稿为官方'),
                      ),
                    ),
                    Tooltip(
                      message: rulesSupported ? '' : rulesUnsupportedReason,
                      child: TextButton.icon(
                        onPressed: widget.writable && rulesSupported
                            ? () async {
                                await showSalaryGroupsDialog(
                                    context, widget.service.repo.db);
                                widget.onChanged();
                              }
                            : null,
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('计薪组'),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.writable
                          ? () async {
                        await showStudentReclassification(
                            context, widget.service.repo.db);
                        widget.onChanged();
                      }
                          : null,
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('学生归类'),
                    ),
                    if (!rulesSupported)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(rulesUnsupportedReason),
                      ),
                  ],
                ),
              ],
            ),
            if (!rulesSupported)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '「加入官方机构」「新建规则机构」「规则包分享」「投稿为官方」「计薪组」：$rulesUnsupportedReason',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (rulesSupported)
              RuleShareUpdateNotice(db: widget.service.repo.db),
            if (rulesSupported)
              RuleSubmissionNotice(
                  db: widget.service.repo.db, onChanged: widget.onChanged),
            const SizedBox(height: 12),
            for (final institution in widget.institutions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(formatInstitutionLabel(institution)),
                subtitle: Text(
                  _institutionSubtitle(institution),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (institution.rulesMode) ...[
                      TextButton(
                          onPressed: widget.writable
                              ? () => _openRules(institution)
                              : null,
                          child: const Text('规则设置')),
                      TextButton(
                        onPressed: widget.writable
                            ? () => _delete(institution)
                            : null,
                        child: const Text('删除'),
                      ),
                    ],
                  ],
                ),
              ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$fulltimeSalaryDisplayName明细',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _trialYearMonth,
                    decoration: const InputDecoration(
                      labelText: '月份',
                      hintText: '2026-08',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (trials.isEmpty)
              Text(
                '当前月份暂无启用「$fulltimeSalaryDisplayName」的机构，或规则尚未配置完整。',
              )
            else
              for (final trial in trials)
                Card.outlined(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _ComplexTrialTile(trial: trial),
                  ),
                ),
            if (_editingId != null) ...[
              const Divider(),
              Text(
                _isCreating ? '新建机构' : '编辑机构',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              TextField(
                controller: _name,
                enabled: !isBuiltinInstitution(_editingId),
                decoration: const InputDecoration(
                    labelText: '机构名称', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _teacher,
                decoration: const InputDecoration(
                    labelText: '教师名（可选）', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              if (_isCreating)
                DropdownButtonFormField<InstitutionSalaryRuleKind>(
                  initialValue: _ruleKind,
                  decoration: InputDecoration(
                    labelText: '薪资规则类型',
                    helperText: _ruleKind.shortDescription,
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final kind in InstitutionSalaryRuleKind.values)
                      DropdownMenuItem(
                        value: kind,
                        child: Text(kind.displayName),
                      ),
                  ],
                  onChanged: _onRuleKindChanged,
                )
              else
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: '薪资规则类型',
                    helperText: _ruleKind.shortDescription,
                    border: const OutlineInputBorder(),
                  ),
                  child: Text(_ruleKind.displayName),
                ),
              const SizedBox(height: 12),
              InstitutionDurationPresetsEditor(
                value: _lessonDurationPresets,
                onChanged: (value) =>
                    setState(() => _lessonDurationPresets = value),
              ),
              const SizedBox(height: 8),
              if (_caps.showOvertimeBonus) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用超课时奖金'),
                  value: _overtimeEnabled,
                  onChanged: (value) =>
                      setState(() => _overtimeEnabled = value),
                ),
                if (_overtimeEnabled) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _quota,
                          decoration: const InputDecoration(
                            labelText: '月课时配额',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _overtimePerHour,
                          decoration: const InputDecoration(
                            labelText: '超课时加价(元/时)',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _scope,
                    decoration: const InputDecoration(
                      labelText: '加价范围',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'excess_only', child: Text('仅超额部分')),
                      DropdownMenuItem(value: 'all_hours', child: Text('全部课时')),
                    ],
                    onChanged: (value) =>
                        setState(() => _scope = value ?? 'excess_only'),
                  ),
                ],
                const SizedBox(height: 12),
              ],
              if (_caps.showStudentHourBonusSummary &&
                  _studentHourBonusRule != null) ...[
                Card.outlined(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    title: Text(_ruleKind.displayName),
                    subtitle: Text(
                      formatStudentHourBonusRuleSummary(_studentHourBonusRule!),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_caps.showFulltimeToggle) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('启用$fulltimeSalaryDisplayName'),
                  subtitle: const Text(
                    '开启后首页按底薪+阶梯展示。关闭后立刻改回当前年级时薪（及超课时奖励）。',
                  ),
                  value: _complexEnabled,
                  onChanged: (value) {
                    setState(() {
                      _complexEnabled = value;
                      final id = _editingId;
                      if (id != null && id.isNotEmpty) {
                        widget.service.setComplexSalaryEnabled(id, value);
                        widget.onChanged();
                      }
                    });
                  },
                ),
                if (_complexEnabled) ...[
                  Text(
                    fulltimeSalaryDisplayName,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '首页金额按底薪 + 任务课时阶梯展示。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _taskHours,
                    decoration: const InputDecoration(
                      labelText: '任务课时（低于此课时只发底薪，不按课时计费）',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('底薪占比档（高中课时/总课时）'),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _baseTiers.add(
                              _BaseTierDraft(
                                  ratioMin: '0',
                                  ratioMax: '1',
                                  baseSalary: '0'),
                            );
                          });
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('加一档'),
                      ),
                    ],
                  ),
                  for (var i = 0; i < _baseTiers.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _baseTiers[i].ratioMin,
                              decoration: const InputDecoration(
                                labelText: '占比起',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _baseTiers[i].ratioMax,
                              decoration: const InputDecoration(
                                labelText: '占比止',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _baseTiers[i].baseSalary,
                              decoration: const InputDecoration(
                                labelText: '底薪',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          IconButton(
                            onPressed: _baseTiers.length <= 1
                                ? null
                                : () => setState(() => _baseTiers.removeAt(i)),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('超额总课时区间（只对超过任务课时的部分计费）'),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _ladderTiers.add(
                              _LadderTierDraft(
                                  fromHour: '0', toHour: '', hourlyRate: '0'),
                            );
                            _ensureGradeRateLengths();
                          });
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('加一档'),
                      ),
                    ],
                  ),
                  for (var i = 0; i < _ladderTiers.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ladderTiers[i].fromHour,
                              decoration: InputDecoration(
                                labelText: '区间${i + 1}起',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _ladderTiers[i].toHour,
                              decoration: const InputDecoration(
                                labelText: '区间止(空=无限)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _ladderTiers[i].hourlyRate,
                              decoration: const InputDecoration(
                                labelText: '默认元/时',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          IconButton(
                            onPressed: _ladderTiers.isEmpty
                                ? null
                                : () => setState(() {
                                      _ladderTiers.removeAt(i);
                                      _ensureGradeRateLengths();
                                    }),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(child: Text('年级超额单价（与上面的区间一一对应）')),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _gradeLadders.add(
                              _GradeLadderDraft.empty(_gradeLadders.length + 1,
                                  _ladderTiers.length),
                            );
                          });
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('加一行'),
                      ),
                    ],
                  ),
                  for (var i = 0; i < _gradeLadders.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 72,
                            child: TextField(
                              controller: _gradeLadders[i].gradeLabel,
                              decoration: const InputDecoration(
                                labelText: '年级',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 88,
                            child: TextField(
                              controller: _gradeLadders[i].gradeLevel,
                              decoration: const InputDecoration(
                                labelText: '代号',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          FilterChip(
                            label: const Text('高中'),
                            selected: _gradeLadders[i].countsAsSenior,
                            onSelected: (value) {
                              setState(() =>
                                  _gradeLadders[i].countsAsSenior = value);
                            },
                          ),
                          const SizedBox(width: 6),
                          for (var j = 0;
                              j < _gradeLadders[i].rates.length;
                              j++) ...[
                            Expanded(
                              child: TextField(
                                controller: _gradeLadders[i].rates[j],
                                decoration: InputDecoration(
                                  labelText: '档${j + 1}',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                            if (j < _gradeLadders[i].rates.length - 1)
                              const SizedBox(width: 6),
                          ],
                          IconButton(
                            onPressed: () =>
                                setState(() => _gradeLadders.removeAt(i)),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
              ],
              Row(
                children: [
                  const Text('年级档位'),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _rates.add(_GradeRateDraft.empty(_rates.length + 1));
                      });
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('加一行'),
                  ),
                ],
              ),
              if (_rates.isEmpty && _caps.allowEmptyGradeRates)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '可先不配年级；正式课需自行添加年级时薪。试听按一口价，不按年级。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              for (var i = 0; i < _rates.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _rates[i].gradeLabel,
                          decoration: const InputDecoration(
                            labelText: '年级标签',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 88,
                        child: TextField(
                          controller: _rates[i].hourlyRate,
                          decoration: const InputDecoration(
                            labelText: '正式',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      if (_caps.showGradeTrialRate) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 88,
                          child: TextField(
                            controller: _rates[i].trialRate,
                            decoration: const InputDecoration(
                              labelText: '试听',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                      if (_caps.showGradeConversionReward) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 88,
                          child: TextField(
                            controller: _rates[i].conversionRewardHours,
                            decoration: const InputDecoration(
                              labelText: '转化h',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                      if (_caps.showFulltimeToggle &&
                          _complexEnabled &&
                          _gradeLadders.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 100,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: '计费档',
                              border: OutlineInputBorder(),
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                isDense: true,
                                isExpanded: true,
                                value: _gradeLadders.any(
                                  (g) =>
                                      g.gradeLevel.text.trim() ==
                                      _rates[i].billingGradeLevel,
                                )
                                    ? _rates[i].billingGradeLevel
                                    : '',
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('自身',
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                  for (final g in _gradeLadders)
                                    DropdownMenuItem(
                                      value: g.gradeLevel.text.trim(),
                                      child: Text(
                                        g.gradeLabel.text.trim().isEmpty
                                            ? g.gradeLevel.text.trim()
                                            : g.gradeLabel.text.trim(),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) => setState(
                                  () => _rates[i].billingGradeLevel = v ?? '',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      IconButton(
                        onPressed:
                            (!_caps.allowEmptyGradeRates && _rates.length <= 1)
                                ? null
                                : () => setState(() => _rates.removeAt(i)),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  FilledButton(onPressed: _save, child: const Text('保存')),
                  const SizedBox(width: 8),
                  TextButton(onPressed: _cancel, child: const Text('取消')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GradeRateDraft {
  _GradeRateDraft({
    required this.gradeLevel,
    required this.gradeLabel,
    required this.hourlyRate,
    required this.trialRate,
    required this.conversionRewardHours,
    this.billingGradeLevel = '',
  });

  factory _GradeRateDraft.fromModel(InstitutionGradeRate rate) {
    return _GradeRateDraft(
      gradeLevel: TextEditingController(text: rate.gradeLevel),
      gradeLabel: TextEditingController(text: rate.gradeLabel),
      hourlyRate: TextEditingController(text: '${rate.hourlyRate}'),
      trialRate: TextEditingController(text: '${rate.trialRate}'),
      conversionRewardHours:
          TextEditingController(text: '${rate.conversionRewardHours}'),
      billingGradeLevel: rate.billingGradeLevel,
    );
  }

  factory _GradeRateDraft.empty(int index) {
    return _GradeRateDraft(
      gradeLevel: TextEditingController(text: 'custom_$index'),
      gradeLabel: TextEditingController(text: '自定义$index'),
      hourlyRate: TextEditingController(text: '90'),
      trialRate: TextEditingController(text: '30'),
      conversionRewardHours: TextEditingController(text: '0'),
    );
  }

  final TextEditingController gradeLevel;
  final TextEditingController gradeLabel;
  final TextEditingController hourlyRate;
  final TextEditingController trialRate;
  final TextEditingController conversionRewardHours;

  /// 计费归并 key，空字符串表示使用自身
  String billingGradeLevel;
}

class _BaseTierDraft {
  _BaseTierDraft({
    required String ratioMin,
    required String ratioMax,
    required String baseSalary,
  })  : ratioMin = TextEditingController(text: ratioMin),
        ratioMax = TextEditingController(text: ratioMax),
        baseSalary = TextEditingController(text: baseSalary);

  factory _BaseTierDraft.fromModel(ComplexSalaryBaseTier tier) {
    return _BaseTierDraft(
      ratioMin: '${tier.ratioMin}',
      ratioMax: '${tier.ratioMax}',
      baseSalary: '${tier.baseSalary}',
    );
  }

  final TextEditingController ratioMin;
  final TextEditingController ratioMax;
  final TextEditingController baseSalary;
}

class _GradeLadderDraft {
  _GradeLadderDraft({
    required this.gradeLevel,
    required this.gradeLabel,
    required this.countsAsSenior,
    required this.rates,
  });

  factory _GradeLadderDraft.fromModel(
      ComplexSalaryGradeRate row, int bandCount) {
    final rates = [
      for (var i = 0; i < bandCount; i++)
        TextEditingController(
          text: i < row.rates.length ? '${row.rates[i]}' : '0',
        ),
    ];
    return _GradeLadderDraft(
      gradeLevel: TextEditingController(text: row.gradeLevel),
      gradeLabel: TextEditingController(text: row.gradeLabel),
      countsAsSenior: row.countsAsSenior,
      rates: rates,
    );
  }

  factory _GradeLadderDraft.empty(int index, int bandCount) {
    return _GradeLadderDraft(
      gradeLevel: TextEditingController(text: 'grade_$index'),
      gradeLabel: TextEditingController(text: '年级$index'),
      countsAsSenior: false,
      rates: [
        for (var i = 0; i < bandCount; i++) TextEditingController(text: '0')
      ],
    );
  }

  final TextEditingController gradeLevel;
  final TextEditingController gradeLabel;
  bool countsAsSenior;
  final List<TextEditingController> rates;
}

class _LadderTierDraft {
  _LadderTierDraft({
    required String fromHour,
    required String toHour,
    required String hourlyRate,
  })  : fromHour = TextEditingController(text: fromHour),
        toHour = TextEditingController(text: toHour),
        hourlyRate = TextEditingController(text: hourlyRate);

  factory _LadderTierDraft.fromModel(ComplexSalaryLadderTier tier) {
    return _LadderTierDraft(
      fromHour: '${tier.fromHour}',
      toHour: tier.toHour?.toString() ?? '',
      hourlyRate: '${tier.hourlyRate}',
    );
  }

  final TextEditingController fromHour;
  final TextEditingController toHour;
  final TextEditingController hourlyRate;
}

class _ComplexTrialTile extends StatelessWidget {
  const _ComplexTrialTile({required this.trial});

  final InstitutionComplexSalaryTrial trial;

  @override
  Widget build(BuildContext context) {
    final item = trial.breakdown;
    final matched = item.matchedBaseTier;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatInstitutionLabel(trial.institution),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          '月份 ${item.yearMonth} · ${item.sessionCount} 次 · 总课时 ${item.completedHours}h · 高中 ${item.seniorHours}h',
        ),
        Text(
          '高中占比 ${(item.seniorRatio * 100).toStringAsFixed(1)}% · 任务课时 ${item.taskHours}h',
        ),
        const SizedBox(height: 4),
        Text(
          item.reachedTaskHours
              ? '已超任务课时：底薪 ¥${item.baseSalary.toStringAsFixed(2)}'
                  '${matched == null ? '' : '（占比档 ${(matched.ratioMin * 100).toStringAsFixed(0)}%~${(matched.ratioMax * 100).toStringAsFixed(0)}%）'}'
              : '未超任务课时：只发底薪 ¥${item.baseSalary.toStringAsFixed(2)}，不按课时计费'
                  '${matched == null ? '' : '（占比档 ${(matched.ratioMin * 100).toStringAsFixed(0)}%~${(matched.ratioMax * 100).toStringAsFixed(0)}%）'}',
        ),
        Text(
          '超额 ${item.excessHours.toStringAsFixed(2)}h · 阶梯工资 ¥${item.ladderPay.toStringAsFixed(2)} · 总工资 ¥${item.totalSalary.toStringAsFixed(2)}',
        ),
        if (trial.institution.complexSalaryRule != null &&
            item.taskCoveredByGrade.values.any((hours) => hours > 0))
          Text(
            '任务课时优先覆盖：${[
              for (final entry in item.taskCoveredByGrade.entries)
                if (entry.value > 0)
                  '${complexSalaryGradeLabel(trial.institution.complexSalaryRule!, entry.key)} ${entry.value.toStringAsFixed(2)}h',
            ].join('、')}',
          ),
        if (item.ladderSteps.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final step in item.ladderSteps)
                  Text(
                    '${step.gradeLabel.isEmpty ? '' : '${step.gradeLabel} '}'
                    '${step.fromHour}-${step.toHour ?? '∞'}h: '
                    '${step.hours.toStringAsFixed(2)}h × ¥${step.hourlyRate.toStringAsFixed(2)} = ¥${step.amount.toStringAsFixed(2)}',
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

