import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/domain/services/legacy_institution_exit.dart';

Future<void> showLegacyInstitutionExitWizard(
  BuildContext context, {
  required Database db,
  required String dataDir,
  required bool writable,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => LegacyInstitutionExitWizard(
      db: db,
      dataDir: dataDir,
      writable: writable,
    ),
  );
}

class LegacyInstitutionExitWizard extends StatefulWidget {
  const LegacyInstitutionExitWizard({
    super.key,
    required this.db,
    required this.dataDir,
    required this.writable,
  });

  final Database db;
  final String dataDir;
  final bool writable;

  @override
  State<LegacyInstitutionExitWizard> createState() =>
      _LegacyInstitutionExitWizardState();
}

class _LegacyInstitutionExitWizardState
    extends State<LegacyInstitutionExitWizard> {
  late final LegacyInstitutionExitService _service =
      LegacyInstitutionExitService(widget.db);
  String? _sourceId;
  String? _targetId;
  final Map<String, String> _gradeMapping = {};
  LegacyExitPreview? _preview;
  String? _backupPath;
  String? _error;
  String? _done;

  @override
  Widget build(BuildContext context) {
    final sources = _service.legacyInstitutions();
    final targets = _service.rulesTargets();
    return AlertDialog(
      title: const Text('旧机构退出'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('按机构当前是否仍为旧算法识别，不按名称自动匹配目标机构。历史金额只冻结、不重算。'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _sourceId,
                decoration: const InputDecoration(labelText: '旧机构'),
                items: [
                  for (final item in sources)
                    DropdownMenuItem(
                      value: '${item['id']}',
                      child: Text('${item['name']}'),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _sourceId = value;
                  _preview = null;
                }),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _targetId,
                decoration: const InputDecoration(labelText: '目标规则机构'),
                items: [
                  for (final item in targets)
                    DropdownMenuItem(
                      value: '${item['id']}',
                      child: Text('${item['name']}'),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _targetId = value;
                  _preview = null;
                }),
              ),
              if (_sourceId != null && _targetId != null) ...[
                const SizedBox(height: 8),
                const Text('年级映射（不按名称自动匹配；未改则沿用原年级代号）'),
                for (final grade in _sourceGrades())
                  TextFormField(
                    initialValue: _gradeMapping[grade] ?? grade,
                    decoration: InputDecoration(labelText: '来源年级 $grade'),
                    onChanged: (value) => _gradeMapping[grade] = value.trim(),
                  ),
              ],
              const SizedBox(height: 12),
              if (_preview != null) ...[
                Text('学生 ${_preview!.studentCount}，课次 ${_preview!.sessionCount}，未记 ${_preview!.unrecordedCount}'),
                Text('历史薪资 ${_preview!.frozenRecordCount} 笔，合计 ${_preview!.frozenAmount.toStringAsFixed(2)}'),
                Text('已结算 ${_preview!.settledCount}，未结算 ${_preview!.unsettledCount}（退出时保持原状态）'),
                if (_preview!.pendingRewards.isNotEmpty)
                  Text('未确定奖励 ${_preview!.pendingRewards.length} 笔，确认处理前不能删除来源机构'),
                for (final reason in _preview!.blockers) Text(reason),
                if (_backupPath != null) Text('备份：$_backupPath'),
              ],
              if (_error != null)
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              if (_done != null) Text(_done!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: _sourceId == null ? null : _runPreview,
          child: const Text('预览'),
        ),
        FilledButton(
          onPressed: !widget.writable ||
                  _preview == null ||
                  !_preview!.canDelete
              ? null
              : _apply,
          child: const Text('备份并执行'),
        ),
      ],
    );
  }

  List<String> _sourceGrades() {
    if (_sourceId == null) return const [];
    return [
      for (final row in widget.db.select(
          'SELECT DISTINCT grade_level FROM tutoring_classes WHERE institution_id = ? ORDER BY grade_level',
          [_sourceId]))
        '${row['grade_level']}',
    ];
  }

  void _runPreview() {
    try {
      setState(() {
        _error = null;
        _preview = _service.preview(
          sourceInstitutionId: _sourceId!,
          targetInstitutionId: _targetId,
          gradeMapping: Map<String, String>.from(_gradeMapping),
        );
      });
    } catch (error) {
      setState(() => _error = userErrorMessage(error));
    }
  }

  void _apply() {
    try {
      final backup = _service.backupTo('${widget.dataDir}/legacy-exit-backups');
      _service.apply(
        sourceInstitutionId: _sourceId!,
        targetInstitutionId: _targetId!,
        gradeMapping: Map<String, String>.from(_gradeMapping),
        backupPath: backup,
      );
      setState(() {
        _backupPath = backup;
        _done = '已冻结历史金额并转移未记课程。真实账目请先核对本预览。';
        _error = null;
      });
    } catch (error) {
      setState(() => _error = userErrorMessage(error));
    }
  }
}
