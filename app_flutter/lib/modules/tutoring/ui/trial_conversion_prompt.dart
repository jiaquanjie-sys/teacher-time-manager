import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_profile_fields.dart';

/// 试听记课完成后询问是否转化；选「去转化」再填学生档案。
/// 返回是否已成功转化。已转化或用户取消则返回 false。
Future<bool> promptTrialConversion({
  required BuildContext context,
  required TutoringService tutoring,
  required TutoringSession session,
  List<SalaryInstitution>? institutions,
}) async {
  if (session.lessonType != LessonType.trial) return false;
  if (isTrialSessionConverted(session.notes)) return false;

  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('转化为正式学生？'),
      content: Text(
        '试听「${extractTrialStudentName(session.notes)}」已记课完成。是否现在转化为正式学生？',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('稍后再说'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('去转化'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;

  final usable = RulesInstitutionService.usableForNewStudents(tutoring.repo);
  final requested = institutions ?? usable;
  final list = [
    for (final item in requested)
      if (usable.any((usableItem) => usableItem.id == item.id)) item,
  ];
  final pool = tutoring.repo.classById(session.classId);
  final trialKind = normalizeTrialKind(session.trialKind);
  final result = await showDialog<_TrialConvertFormResult>(
    context: context,
    builder: (context) => _TrialConvertFormDialog(
      institutions: list,
      initialName: extractTrialStudentName(session.notes),
      initialGradeLevel: pool?.gradeLevel ?? 'senior_1',
      initialInstitutionId: list.any((item) => item.id == pool?.institutionId)
          ? pool!.institutionId!
          : (list.isEmpty ? '' : list.first.id),
      trialKind: trialKind,
    ),
  );
  if (result == null || !context.mounted) return false;

  try {
    tutoring.convertTrialToStudent(
      trialSessionId: session.id,
      studentName: result.name,
      gradeLevel: result.gradeLevel,
      subject: result.subject,
      customHourlyRate: result.customHourlyRate,
      institutionId: result.institutionId,
      textbookVersionPreset: result.profile.textbookVersionPreset,
      textbookVersionCustom: result.profile.textbookVersionCustom,
      academicPerformance: result.profile.academicPerformance,
      schoolProgress: result.profile.schoolProgress,
    );
    return true;
  } on AppException {
    rethrow;
  }
}

class _TrialConvertFormResult {
  const _TrialConvertFormResult({
    required this.name,
    required this.subject,
    required this.gradeLevel,
    required this.institutionId,
    required this.customHourlyRate,
    this.profile = const StudentProfileValues(),
  });

  final String name;
  final String subject;
  final String gradeLevel;
  final String? institutionId;
  final double? customHourlyRate;
  final StudentProfileValues profile;
}

class _TrialConvertFormDialog extends StatefulWidget {
  const _TrialConvertFormDialog({
    required this.institutions,
    required this.initialName,
    required this.initialGradeLevel,
    required this.initialInstitutionId,
    required this.trialKind,
  });

  final List<SalaryInstitution> institutions;
  final String initialName;
  final String initialGradeLevel;
  final String initialInstitutionId;
  final String trialKind;

  @override
  State<_TrialConvertFormDialog> createState() => _TrialConvertFormDialogState();
}

class _TrialConvertFormDialogState extends State<_TrialConvertFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _subject;
  late final TextEditingController _customRate;
  late String _institutionId;
  late String _gradeLevel;
  var _pricingMode = 'grade';
  var _profile = const StudentProfileValues();

  String get _fallbackInstitutionId =>
      widget.institutions.isEmpty ? '' : widget.institutions.first.id;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _subject = TextEditingController();
    _customRate = TextEditingController();
    _institutionId = widget.institutions.any((item) => item.id == widget.initialInstitutionId)
        ? widget.initialInstitutionId
        : _fallbackInstitutionId;
    _gradeLevel = widget.initialGradeLevel;
  }

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _customRate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gradeOptions =
        gradeOptionsForInstitution(_institutionId, widget.institutions);
    return AlertDialog(
      title: const Text('试听转化'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.trialKind == trialKindExpand
                      ? '试听类型：扩科（转化不发放奖励课时）'
                      : '试听类型：新签（转化发放奖励课时）',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '学生姓名',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _subject,
                decoration: const InputDecoration(
                  labelText: '科目',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _pricingMode,
                decoration: const InputDecoration(
                  labelText: '计价方式',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'grade', child: Text('机构年级档位')),
                  DropdownMenuItem(value: 'custom', child: Text('自定义单价')),
                ],
                onChanged: (value) =>
                    setState(() => _pricingMode = value ?? 'grade'),
              ),
              if (widget.institutions.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('还没有机构时，请改用自定义单价。'),
                  ),
                ),
              if (widget.institutions.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: widget.institutions.any((item) => item.id == _institutionId)
                      ? _institutionId
                      : _fallbackInstitutionId,
                  decoration: const InputDecoration(
                    labelText: '机构',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final item in widget.institutions)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(formatInstitutionLabel(item)),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _institutionId = value ?? _fallbackInstitutionId;
                      final options = gradeOptionsForInstitution(
                        _institutionId,
                        widget.institutions,
                      );
                      if (options.isNotEmpty &&
                          !options.any((item) => item.value == _gradeLevel)) {
                        _gradeLevel = options.first.value;
                      }
                    });
                  },
                ),
              ],
              if (_pricingMode == 'grade') ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: gradeOptions.any((item) => item.value == _gradeLevel)
                      ? _gradeLevel
                      : (gradeOptions.isEmpty
                          ? _gradeLevel
                          : gradeOptions.first.value),
                  decoration: const InputDecoration(
                    labelText: '年级',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final item in gradeOptions)
                      DropdownMenuItem(
                        value: item.value,
                        // 规则模式机构的价格在规则参数里，年级行不带价格。
                        child: Text(widget.institutions.any(
                                (i) => i.id == _institutionId && i.rulesMode)
                            ? item.label
                            : '${item.label}（¥${item.hourlyRate}/时）'),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _gradeLevel = value ?? _gradeLevel),
                ),
              ] else ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customRate,
                  decoration: const InputDecoration(
                    labelText: '自定义单价（元/时）',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              StudentProfileFields(
                value: _profile,
                onChanged: (value) => setState(() => _profile = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            double? rate;
            if (_pricingMode == 'custom') {
              final parsed = parseCustomHourlyRateText(_customRate.text);
              if (parsed.error != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(parsed.error!)),
                );
                return;
              }
              rate = parsed.value;
            }
            final institutionId = _institutionId.trim();
            Navigator.pop(
              context,
              _TrialConvertFormResult(
                name: name,
                subject: _subject.text.trim(),
                gradeLevel: _gradeLevel,
                institutionId: _pricingMode == 'custom' && institutionId.isEmpty
                    ? null
                    : (institutionId.isEmpty ? null : institutionId),
                customHourlyRate: rate,
                profile: _profile,
              ),
            );
          },
          child: const Text('确认转化'),
        ),
      ],
    );
  }
}
