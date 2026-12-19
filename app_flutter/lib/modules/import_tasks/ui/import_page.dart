import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/files/picked_file_bytes.dart';
import 'package:teacher_time_manager/data/files/spreadsheet_matrix.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/import_task_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/import_task.dart';
import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/services/import_task_service.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_import.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_parser.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/import_tasks/ui/schedule_excel_import_panel.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
  });

  final Database database;
  final AppClock clock;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final ScheduleExcelImportService _scheduleImport;
  late final ImportTaskService _taskImport;

  var _busy = false;
  String? _excelName;
  ScheduleImportPreview? _excelPreview;

  final _textController = TextEditingController();
  ImportBatch? _batch;
  List<ImportItem> _previewRows = const [];
  ConfirmResult? _confirmResult;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    final agenda = AgendaRepository(widget.database, salaryWritePolicy: OfficialSalaryWritePolicy(widget.database));
    _scheduleImport = ScheduleExcelImportService(
      schedule: SchoolScheduleService(agenda, clock: widget.clock),
      settings: UserSettingsRepository(widget.database),
    );
    _taskImport = ImportTaskService(
      ImportTaskRepository(widget.database),
      clock: widget.clock,
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pickExcel() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xls', 'xlsx'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final bytes = await readPlatformFileBytes(file);
      final decoded = decodeSpreadsheetBytes(bytes);
      if (!looksLikeSchoolScheduleMatrix(decoded.matrix)) {
        throw const AppException('未识别为本校教师矩阵课表，请对照 docs/samples 格式');
      }
      final preview = _scheduleImport.parseMatrix(
        decoded.matrix,
        sheetName: decoded.sheetName,
      );
      if (!mounted) return;
      setState(() {
        _excelName = file.name;
        _excelPreview = preview;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = userErrorMessage(error);
        _excelPreview = null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<ScheduleImportResult?> _importExcel(ScheduleImportMode mode) async {
    final preview = _excelPreview;
    if (preview == null) return null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认导入课表'),
        content: Text(
          mode == ScheduleImportMode.replace
              ? '将替换 Excel 中涉及时段的已有排课并写入新数据，是否继续？'
              : '将合并写入课表（冲突行将跳过），是否继续？',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('导入')),
        ],
      ),
    );
    if (confirmed != true) return null;
    setState(() => _busy = true);
    try {
      final result = _scheduleImport.importParsed(preview, mode: mode);
      if (!mounted) return result;
      setState(() {
        _excelPreview = result.preview;
        _message = result.entriesWritten > 0
            ? '导入完成：写入 ${result.entriesWritten} 条排课'
            : '未写入任何排课，请检查预览与冲突提示';
      });
      return result;
    } catch (error) {
      if (!mounted) return null;
      setState(() {
        _message = userErrorMessage(error);
      });
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _parseTaskText({ImportSource source = ImportSource.text}) async {
    setState(() {
      _busy = true;
      _message = '';
      _confirmResult = null;
    });
    try {
      final batch = _taskImport.importFromText(_textController.text, source: source);
      final rows = _taskImport.previewBatch(batch.id);
      if (!mounted) return;
      setState(() {
        _batch = batch;
        _previewRows = rows;
        _message = '已解析 ${rows.length} 条，请核对预览后确认（未确认前不会写入业务库）';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = userErrorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      setState(() => _message = '剪贴板为空，请先复制要导入的文本');
      return;
    }
    _textController.text = text;
    await _parseTaskText(source: ImportSource.clipboard);
  }

  Future<void> _pickCsvOrTxt() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null) return;
    if (file.size > maxImportFileBytes) {
      setState(() => _message = '单文件不能超过 5MB（I-002）');
      return;
    }
    final bytes = await readPlatformFileBytes(file);
    _textController.text = utf8.decode(bytes);
    await _parseTaskText(source: ImportSource.csv);
  }

  Future<void> _confirmTasks() async {
    final batch = _batch;
    if (batch == null) {
      setState(() => _message = '请先解析预览');
      return;
    }
    final selected = _previewRows.where((row) => row.userConfirmed).length;
    if (selected == 0) {
      setState(() => _message = '请至少勾选一项要导入的内容');
      return;
    }
    setState(() => _busy = true);
    try {
      final result = _taskImport.confirmBatch(
        batch.id,
        [
          for (final row in _previewRows)
            ImportItemEdit(
              id: row.id,
              parsedTitle: row.parsedTitle,
              parsedDeadline: row.parsedDeadline,
              parsedDurationMinutes: row.parsedDurationMinutes,
              parsedType: row.parsedType,
              parsedPriority: row.parsedPriority,
              parsedCategory: row.parsedCategory,
              userConfirmed: row.userConfirmed,
            ),
        ],
      );
      if (!mounted) return;
      setState(() {
        _confirmResult = result;
        _batch = ImportBatch(
          id: batch.id,
          source: batch.source,
          rawContent: batch.rawContent,
          status: ImportBatchStatus.confirmed,
          createdAt: batch.createdAt,
        );
        final errorPart = result.errors.isEmpty ? '' : '；${result.errors.length} 项失败';
        _message = '确认完成：成功 ${result.created} 项，跳过 ${result.skipped} 项$errorPart';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = userErrorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: const Color(0xFFF4F7F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导入', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  '学校课表 Excel 与任务文本导入。确认前不会写入业务库。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TabBar(
            controller: _tabs,
            tabs: const [
              Tab(text: '学校课表 Excel'),
              Tab(text: '任务文本 / CSV'),
            ],
          ),
          if (_message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(_message),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ScheduleExcelImportPanel(
                      fileName: _excelName,
                      preview: _excelPreview,
                      busy: _busy,
                      onPickFile: _pickExcel,
                      onImport: _importExcel,
                    ),
                  ],
                ),
                _TaskTextPanel(
                  controller: _textController,
                  busy: _busy,
                  batch: _batch,
                  rows: _previewRows,
                  result: _confirmResult,
                  onClipboard: _fromClipboard,
                  onParse: () => _parseTaskText(),
                  onPickCsv: _pickCsvOrTxt,
                  onConfirm: _confirmTasks,
                  onRowChanged: (index, row) {
                    setState(() {
                      _previewRows = [
                        for (var i = 0; i < _previewRows.length; i++)
                          if (i == index) row else _previewRows[i],
                      ];
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskTextPanel extends StatelessWidget {
  const _TaskTextPanel({
    required this.controller,
    required this.busy,
    required this.batch,
    required this.rows,
    required this.result,
    required this.onClipboard,
    required this.onParse,
    required this.onPickCsv,
    required this.onConfirm,
    required this.onRowChanged,
  });

  final TextEditingController controller;
  final bool busy;
  final ImportBatch? batch;
  final List<ImportItem> rows;
  final ConfirmResult? result;
  final VoidCallback onClipboard;
  final VoidCallback onParse;
  final VoidCallback onPickCsv;
  final VoidCallback onConfirm;
  final void Function(int index, ImportItem row) onRowChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('多行文本（每行一条任务；CSV 首行可为表头）'),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  minLines: 6,
                  maxLines: 10,
                  decoration: const InputDecoration(
                    hintText: '例如：下周五前完成实训报告批改 约2小时',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: busy ? null : onClipboard,
                      child: const Text('从剪贴板导入'),
                    ),
                    FilledButton(
                      onPressed: busy ? null : onParse,
                      child: Text(busy ? '解析中…' : '解析预览'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : onPickCsv,
                      child: const Text('选择 CSV/TXT'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '预览 · 已选 ${rows.where((row) => row.userConfirmed).length} / ${rows.length}',
                  ),
                  const SizedBox(height: 8),
                  for (var index = 0; index < rows.length; index++)
                    _PreviewRow(
                      row: rows[index],
                      onChanged: (value) => onRowChanged(index, value),
                    ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: busy || batch?.status == ImportBatchStatus.confirmed
                          ? null
                          : onConfirm,
                      child: const Text('确认导入选中项'),
                    ),
                  ),
                  if (result != null) ...[
                    const SizedBox(height: 8),
                    Text('成功 ${result!.created} · 跳过 ${result!.skipped}'),
                    for (final error in result!.errors) Text('${error.itemId}: ${error.message}（错误代码：IMPORT_ITEM）'),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.row, required this.onChanged});

  final ImportItem row;
  final ValueChanged<ImportItem> onChanged;

  @override
  Widget build(BuildContext context) {
    final low = row.confidence < confidenceThreshold;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      color: low ? const Color(0xFFFFF7ED) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Checkbox(
                value: row.userConfirmed,
                onChanged: (value) {
                  onChanged(
                    ImportItem(
                      id: row.id,
                      batchId: row.batchId,
                      rawLine: row.rawLine,
                      parsedTitle: row.parsedTitle,
                      parsedDeadline: row.parsedDeadline,
                      parsedDurationMinutes: row.parsedDurationMinutes,
                      parsedType: row.parsedType,
                      parsedPriority: row.parsedPriority,
                      parsedCategory: row.parsedCategory,
                      confidence: row.confidence,
                      userConfirmed: value ?? false,
                      targetModule: row.targetModule,
                      targetEntityId: row.targetEntityId,
                      createdAt: row.createdAt,
                    ),
                  );
                },
              ),
              Expanded(
                child: Text(
                  row.rawLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF64748B)),
                ),
              ),
              Text('${(row.confidence * 100).round()}%${low ? ' 低' : ''}'),
            ],
          ),
          TextFormField(
            initialValue: row.parsedTitle,
            decoration: const InputDecoration(labelText: '标题', isDense: true),
            onChanged: (value) => onChanged(_copy(row, parsedTitle: value)),
          ),
          Wrap(
            spacing: 8,
            children: [
              DropdownButton<ImportParsedType>(
                value: row.parsedType,
                items: const [
                  DropdownMenuItem(value: ImportParsedType.study, child: Text('学习')),
                  DropdownMenuItem(value: ImportParsedType.fitness, child: Text('健身')),
                  DropdownMenuItem(value: ImportParsedType.tutoring, child: Text('辅导')),
                  DropdownMenuItem(value: ImportParsedType.general, child: Text('通用')),
                  DropdownMenuItem(value: ImportParsedType.unknown, child: Text('未知')),
                ],
                onChanged: (value) {
                  if (value != null) onChanged(_copy(row, parsedType: value));
                },
              ),
              SizedBox(
                width: 220,
                child: AppDateField(
                  label: '截止日期',
                  value: row.parsedDeadline ?? '',
                  hint: null,
                  allowEmpty: true,
                  onChanged: (value) => onChanged(
                    _copy(row, parsedDeadline: value.trim().isEmpty ? null : value.trim()),
                  ),
                ),
              ),
              SizedBox(
                width: 100,
                child: TextFormField(
                  initialValue: '${row.parsedDurationMinutes ?? ''}',
                  decoration: const InputDecoration(labelText: '时长(分)', isDense: true),
                  onChanged: (value) => onChanged(
                    _copy(row, parsedDurationMinutes: int.tryParse(value)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

ImportItem _copy(
  ImportItem row, {
  String? parsedTitle,
  String? parsedDeadline,
  int? parsedDurationMinutes,
  ImportParsedType? parsedType,
  bool? userConfirmed,
}) {
  return ImportItem(
    id: row.id,
    batchId: row.batchId,
    rawLine: row.rawLine,
    parsedTitle: parsedTitle ?? row.parsedTitle,
    parsedDeadline: parsedDeadline ?? row.parsedDeadline,
    parsedDurationMinutes: parsedDurationMinutes ?? row.parsedDurationMinutes,
    parsedType: parsedType ?? row.parsedType,
    parsedPriority: row.parsedPriority,
    parsedCategory: row.parsedCategory,
    confidence: row.confidence,
    userConfirmed: userConfirmed ?? row.userConfirmed,
    targetModule: row.targetModule,
    targetEntityId: row.targetEntityId,
    createdAt: row.createdAt,
  );
}
