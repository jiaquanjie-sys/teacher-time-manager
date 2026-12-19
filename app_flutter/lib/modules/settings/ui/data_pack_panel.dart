import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/data_integrity_cleaner.dart';

class DataPackPanel extends StatefulWidget {
  const DataPackPanel(
      {super.key,
      required this.service,
      this.importData,
      this.canImport = true});

  final DataPackService service;
  final Future<DataPackImportResult> Function(String path, String mode)?
      importData;
  final bool canImport;

  @override
  State<DataPackPanel> createState() => _DataPackPanelState();
}

class _DataPackPanelState extends State<DataPackPanel> {
  var _options = const DataPackExportOptions(
      includeSkinFiles: false, includeNotifications: true);
  var _mode = 'replace';
  var _busy = false;
  String? _message;
  String? _error;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final path = await FilePicker.saveFile(
        dialogTitle: '导出数据包',
        fileName: '时间工作台-数据包-$stamp.ttmpack',
        type: FileType.custom,
        allowedExtensions: ['ttmpack', 'json'],
      );
      if (!mounted) return;
      if (path == null || path.trim().isEmpty) {
        setState(() => _busy = false);
        return;
      }
      await ClientPayroll.ensureCurrentLedger(widget.service.db);
      final result = widget.service.exportToPath(path, _options);
      setState(() {
        _busy = false;
        _message =
            '数据包已导出（约 ${(result.byteSize / 1024).round()} KB）：${result.path}${DataIntegrityCleaner.changed(result.cleanup) ? '；${DataIntegrityCleaner.summary(result.cleanup)}' : ''}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _import() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入数据包'),
        content: Text(
          _mode == 'merge'
              ? '将按主键合并写入。建议先再导出一份备份。'
              : '将清空数据包涉及的表后写入。建议先再导出一份备份。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认导入'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: '导入数据包',
        type: FileType.custom,
        allowedExtensions: ['ttmpack', 'json'],
      );
      final path = picked?.files.single.path;
      if (!mounted) return;
      if (path == null) {
        setState(() => _busy = false);
        return;
      }
      final result = widget.importData == null
          ? widget.service.importFromPath(path, mode: _mode)
          : await widget.importData!(path, _mode);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message =
            '数据包已导入（${result.mode}）。${summarizeTableCounts(result.tableCounts)}。${DataIntegrityCleaner.changed(result.cleanup) ? DataIntegrityCleaner.summary(result.cleanup) : ''}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget check(String label, bool value, ValueChanged<bool> onChanged) {
      return CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: _busy ? null : (next) => onChanged(next ?? false),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
            '直接导入或导出 .ttmpack 数据包，无需管理员审批。兼容旧版数据包；孤立记录会自动清理，导入成功后保存至当前云端账号。'),
        if (!widget.canImport) const Text('当前账号仅可查看，可直接导出；导入需要有效会员并完成云端同步。'),
        check('设置与学期', _options.includeSettings, (v) {
          setState(() => _options = _options.copyWith(includeSettings: v));
        }),
        check('学校课表', _options.includeSchoolSchedule, (v) {
          setState(
              () => _options = _options.copyWith(includeSchoolSchedule: v));
        }),
        check('辅导与机构', _options.includeTutoring, (v) {
          setState(() {
            _options = _options.copyWith(
              includeTutoring: v,
              includeTutoringHistory:
                  v ? _options.includeTutoringHistory : false,
            );
          });
        }),
        check('已上课时与薪资', _options.includeTutoringHistory, (v) {
          setState(() {
            _options = _options.copyWith(
              includeTutoring: v ? true : _options.includeTutoring,
              includeTutoringHistory: v,
            );
          });
        }),
        check('自定义任务', _options.includeCustomTasks, (v) {
          setState(() => _options = _options.copyWith(includeCustomTasks: v));
        }),
        check('导入待办', _options.includeTodos, (v) {
          setState(() => _options = _options.copyWith(includeTodos: v));
        }),
        check('学习', _options.includeStudy, (v) {
          setState(() => _options = _options.copyWith(includeStudy: v));
        }),
        check('健身', _options.includeFitness, (v) {
          setState(() => _options = _options.copyWith(includeFitness: v));
        }),
        check('提醒规则', _options.includeNotifications, (v) {
          setState(() => _options = _options.copyWith(includeNotifications: v));
        }),
        check('节假日', _options.includeHolidays, (v) {
          setState(() => _options = _options.copyWith(includeHolidays: v));
        }),
        RadioGroup<String>(
          groupValue: _mode,
          onChanged: (value) {
            if (_busy || value == null) return;
            setState(() => _mode = value);
          },
          child: const Row(
            children: [
              Expanded(
                child: RadioListTile<String>(
                  dense: true,
                  title: Text('覆盖导入'),
                  value: 'replace',
                ),
              ),
              Expanded(
                child: RadioListTile<String>(
                  dense: true,
                  title: Text('合并导入'),
                  value: 'merge',
                ),
              ),
            ],
          ),
        ),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
        if (_message != null) Text(_message!),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: _busy ? null : _export,
              child: Text(_busy ? '处理中…' : '导出数据包'),
            ),
            OutlinedButton(
              onPressed: _busy || !widget.canImport ? null : _import,
              child: const Text('导入数据包'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _options = const DataPackExportOptions(
                      includeSkinFiles: false, includeNotifications: true)),
              child: const Text('全选默认项'),
            ),
          ],
        ),
      ],
    );
  }
}
