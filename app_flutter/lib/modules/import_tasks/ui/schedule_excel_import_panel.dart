import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';

class ScheduleExcelImportPanel extends StatefulWidget {
  const ScheduleExcelImportPanel({
    super.key,
    required this.fileName,
    required this.preview,
    required this.busy,
    required this.onPickFile,
    required this.onImport,
    this.onClose,
  });

  final String? fileName;
  final ScheduleImportPreview? preview;
  final bool busy;
  final VoidCallback onPickFile;
  final Future<ScheduleImportResult?> Function(ScheduleImportMode mode) onImport;
  final VoidCallback? onClose;

  @override
  State<ScheduleExcelImportPanel> createState() => _ScheduleExcelImportPanelState();
}

class _ScheduleExcelImportPanelState extends State<ScheduleExcelImportPanel> {
  var _mode = ScheduleImportMode.merge;
  var _weekFilter = 0;
  var _showHelp = false;
  ScheduleImportResult? _result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = widget.preview;
    final weeks = {
      if (preview != null) for (final row in preview.rows) row.teachingWeek,
    }.toList()
      ..sort();
    final rows = [
      if (preview != null)
        for (final row in preview.rows)
          if (_weekFilter == 0 || row.teachingWeek == _weekFilter) row,
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('导入教务课表', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (widget.onClose != null)
                  TextButton(onPressed: widget.onClose, child: const Text('关闭')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '支持本校教师矩阵课表 .xls / .xlsx。单元格格式：课程名/(起-止节)周次/校区 教室/教学班。',
              style: theme.textTheme.bodySmall,
            ),
            TextButton(
              onPressed: () => setState(() => _showHelp = !_showHelp),
              child: Text(_showHelp ? '收起格式说明' : '格式说明（docs/samples）'),
            ),
            if (_showHelp)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  '示例：机械基础/(1-2节)1-4周,14-16周(双)/本校区 B811多媒体/机械基础-0021\n'
                  '样例文件：docs/samples/school-schedule-teacher-sample.xls\n'
                  '节次默认对照 docs/samples/school-period-times.md（可在设置中覆盖）。',
                ),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  onPressed: widget.busy ? null : widget.onPickFile,
                  child: const Text('选择 Excel'),
                ),
                DropdownButton<ScheduleImportMode>(
                  value: _mode,
                  items: const [
                    DropdownMenuItem(
                      value: ScheduleImportMode.merge,
                      child: Text('合并（跳过冲突）'),
                    ),
                    DropdownMenuItem(
                      value: ScheduleImportMode.replace,
                      child: Text('替换（覆盖同时段）'),
                    ),
                  ],
                  onChanged: widget.busy
                      ? null
                      : (value) {
                          if (value != null) setState(() => _mode = value);
                        },
                ),
                if (weeks.isNotEmpty)
                  DropdownButton<int>(
                    value: _weekFilter,
                    items: [
                      const DropdownMenuItem(value: 0, child: Text('预览全部周')),
                      for (final week in weeks)
                        DropdownMenuItem(value: week, child: Text('第 $week 周')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _weekFilter = value);
                    },
                  ),
                if (widget.fileName != null) Text('已选：${widget.fileName}'),
              ],
            ),
            if (widget.busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            if (preview != null) ...[
              const SizedBox(height: 8),
              if (preview.meta.semesterLabel != null)
                Text('学期：${preview.meta.semesterLabel}'),
              if (preview.meta.teacherName != null)
                Text(
                  '教师：${preview.meta.teacherName}'
                  '${preview.meta.teacherId == null ? '' : '（${preview.meta.teacherId}）'}',
                ),
              if (preview.meta.totalWeeks != null)
                Text('共 ${preview.meta.totalWeeks} 周 · 展开 ${preview.rows.length} 条排课'),
              for (final warning in preview.warnings)
                Text(warning, style: const TextStyle(color: Color(0xFFB45309))),
              for (final error in preview.errors)
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              const SizedBox(height: 8),
              SizedBox(
                height: 240,
                child: rows.isEmpty
                    ? const Center(child: Text('当前筛选无预览行'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          return ListTile(
                            dense: true,
                            tileColor: row.hasConflict ? const Color(0xFFFFF1F2) : null,
                            title: Text(
                              '第${row.teachingWeek}周 ${dayOfWeekLabel(row.dayOfWeek)} '
                              '${row.startTime}–${row.endTime}  ${row.courseName}',
                            ),
                            subtitle: Text(
                              '${row.className} · ${row.location}'
                              '${row.periodLabel == null ? '' : ' · ${row.periodLabel}节'}'
                              '${row.hasConflict ? ' · ${row.conflictReason}' : ''}',
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: widget.busy || preview.errors.isNotEmpty
                      ? null
                      : () async {
                          final result = await widget.onImport(_mode);
                          if (!mounted) return;
                          setState(() => _result = result);
                        },
                  child: const Text('确认导入预览条目'),
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 8),
              Text(
                _result!.dryRun
                    ? '预览完成，未写入。'
                    : '导入完成：新建 ${_result!.coursesCreated} 门课程，写入 ${_result!.entriesWritten} 条，'
                        '跳过 ${_result!.entriesSkipped} 条'
                        '${_result!.entriesDeleted > 0 ? '，替换删除 ${_result!.entriesDeleted} 条' : ''}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
