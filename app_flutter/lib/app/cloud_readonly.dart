import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';

/// Expired accounts never construct the editable workspace or its background
/// writers. The data browser and export need no database mutations.
class CloudReadonly extends StatefulWidget {
  const CloudReadonly({super.key, required this.service});
  final DataPackService service;
  @override
  State<CloudReadonly> createState() => _CloudReadonlyState();
}

class _CloudReadonlyState extends State<CloudReadonly> {
  static const labels = {
    'semesters': '学期',
    'courses': '课程',
    'schedule_entries': '学校课表',
    'tutoring_classes': '学生与班级',
    'tutoring_schedules': '辅导排课',
    'tutoring_schedule_dates': '辅导课次',
    'tutoring_sessions': '上课记录',
    'salary_records': '工资记录',
    'salary_institutions': '机构',
    'salary_institution_grade_rates': '机构课酬',
    'salary_rules': '工资规则',
    'lesson_feedback_records': '课后反馈',
    'lesson_feedback_templates': '反馈模板',
    'lesson_feedback_vocab': '反馈词库',
    'custom_tasks': '自定义任务',
    'import_batches': '导入批次',
    'import_items': '待办事项',
    'study_projects': '学习项目',
    'study_tasks': '学习任务',
    'study_sessions': '学习记录',
    'fitness_goals': '健身目标',
    'fitness_plans': '健身计划',
    'fitness_logs': '健身记录',
    'lesson_prep': '备课资料',
    'user_preferences': '个人设置',
    'notification_rules': '提醒规则',
    'notification_jobs': '提醒记录',
    'public_calendar_holidays': '节假日',
  };
  static const fields = {
    'name': '名称',
    'title': '标题',
    'notes': '备注',
    'status': '状态',
    'start_date': '开始日期',
    'end_date': '结束日期',
    'start_time': '开始时间',
    'end_time': '结束时间',
    'starts_at': '开始时间',
    'ends_at': '结束时间',
    'amount': '金额',
    'calculated_amount': '计算金额',
    'created_at': '创建时间',
    'updated_at': '更新时间',
    'content': '内容',
    'date': '日期',
    'duration_minutes': '时长（分钟）',
    'subject': '科目'
  };
  String table = 'semesters';
  String message = '';
  Future<void> export() async {
    try {
      final path = await FilePicker.saveFile(
          dialogTitle: '导出我的资料', fileName: '我的资料.ttmpack');
      if (path == null) return;
      widget.service.exportToPath(
          path, const DataPackExportOptions(includeNotifications: true));
      if (mounted) setState(() => message = '资料已导出');
    } catch (e) {
      if (mounted) setState(() => message = '导出失败：${userErrorMessage(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.service.dumpTable(table, null);
    return Scaffold(
        body: Padding(
            padding: const EdgeInsets.all(24),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('资料查看', style: Theme.of(context).textTheme.headlineSmall),
              const Text('会员未开通、到期或暂不可用时，可查看和导出已有资料。兑换有效授权码后恢复编辑。'),
              const SizedBox(height: 16),
              Row(children: [
                DropdownButton<String>(
                    value: table,
                    items: [
                      for (final entry in labels.entries)
                        DropdownMenuItem(
                            value: entry.key, child: Text(entry.value))
                    ],
                    onChanged: (value) => setState(() => table = value!)),
                const SizedBox(width: 24),
                FilledButton(onPressed: export, child: const Text('导出全部资料'))
              ]),
              if (message.isNotEmpty) Text(message),
              Text('共 ${rows.length} 条记录'),
              Expanded(
                  child: ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final title = row['name'] ??
                            row['title'] ??
                            row['date'] ??
                            row['starts_at'] ??
                            '记录 ${index + 1}';
                        return Card(
                            child:
                                ExpansionTile(title: Text('$title'), children: [
                          Padding(
                              padding: const EdgeInsets.all(16),
                              child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: SelectableText(row.entries
                                      .map((entry) =>
                                          '${fields[entry.key] ?? entry.key}：${entry.value is Map || entry.value is List ? jsonEncode(entry.value) : entry.value ?? "—"}')
                                      .join('\n'))))
                        ]));
                      })),
            ])));
  }
}
