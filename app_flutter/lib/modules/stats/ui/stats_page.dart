import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';

import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/services/stats_report_service.dart';

class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
  });

  final Database database;
  final AppClock clock;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late final StatsReportService _service;
  var _kind = StatsPeriodKind.week;
  var _loading = true;
  String? _error;
  TutoringSalaryReport? _tutoring;
  StudyReport? _study;
  FitnessReport? _fitness;

  @override
  void initState() {
    super.initState();
    _service = StatsReportService(
      agenda: AgendaRepository(widget.database),
      settings: UserSettingsRepository(widget.database),
      source: StatsSourceRepository(widget.database),
    );
    _reload();
  }

  StatsPeriod get _period =>
      StatsPeriod(kind: _kind, anchor: widget.clock.now());

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tutoring = _service.buildTutoringSalaryReport(widget.clock.now());
      final study = _service.buildStudyReport(_period);
      final fitness = _service.buildFitnessReport(_period);
      if (!mounted) return;
      setState(() {
        _tutoring = tutoring;
        _study = study;
        _fitness = fitness;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _exportTutoring() async {
    await CloudAccountScope.requestDataExport(context, '导出本月辅导薪资与账号资料');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tutoring = _tutoring;
    final study = _study;
    final fitness = _fitness;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('统计详情', style: theme.textTheme.headlineSmall),
                    Text(
                      '辅导薪资、学习分类与运动达成明细',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              DropdownButton<StatsPeriodKind>(
                value: _kind,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _kind = value);
                  _reload();
                },
                items: const [
                  DropdownMenuItem(
                      value: StatsPeriodKind.day, child: Text('今日')),
                  DropdownMenuItem(
                      value: StatsPeriodKind.week, child: Text('本周')),
                  DropdownMenuItem(
                      value: StatsPeriodKind.month, child: Text('本月')),
                  DropdownMenuItem(
                    value: StatsPeriodKind.semester,
                    child: Text('本学期'),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: tutoring == null ? null : _exportTutoring,
                child: const Text('导出数据包'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Material(
              color: const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!,
                    style: const TextStyle(color: Color(0xFFB91C1C))),
              ),
            ),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (tutoring != null && study != null && fitness != null)
            Expanded(
              child: ListView(
                children: [
                  _Card(
                    title: '辅导薪资 · 本月（${tutoring.totalSessions} 次）',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '计算 ${tutoring.calculatedSalary} / 实际 ${tutoring.adjustedSalary} '
                          '${tutoring.currency} · 已结算 ${tutoring.settledSalary} · 未结算 ${tutoring.unsettledSalary}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('日期')),
                              DataColumn(label: Text('班级')),
                              DataColumn(label: Text('时长')),
                              DataColumn(label: Text('计算金额')),
                              DataColumn(label: Text('调整金额')),
                              DataColumn(label: Text('结算')),
                              DataColumn(label: Text('备注')),
                            ],
                            rows: [
                              if (tutoring.sessions.isEmpty)
                                const DataRow(
                                  cells: [
                                    DataCell(Text('暂无记课记录')),
                                    DataCell(Text('')),
                                    DataCell(Text('')),
                                    DataCell(Text('')),
                                    DataCell(Text('')),
                                    DataCell(Text('')),
                                    DataCell(Text('')),
                                  ],
                                )
                              else
                                for (final row in tutoring.sessions)
                                  DataRow(
                                    cells: [
                                      DataCell(Text(row.date)),
                                      DataCell(Text(row.className)),
                                      DataCell(
                                          Text('${row.durationMinutes} 分')),
                                      DataCell(Text('${row.calculatedAmount}')),
                                      DataCell(Text('${row.adjustedAmount}')),
                                      DataCell(Text(row.isSettled ? '是' : '否')),
                                      DataCell(Text(
                                          row.notes.isEmpty ? '—' : row.notes)),
                                    ],
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _Card(
                    title: '学习分类',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '总 ${study.totalMinutes} 分钟 · 日均 ${study.averageDailyMinutes} 分钟 · '
                          '已完成项目 ${study.projectsCompleted} · 逾期 ${study.projectsOverdue}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        if (study.byCategory.isEmpty)
                          const Text('暂无学习记录')
                        else
                          for (final row in study.byCategory)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '${studyCategoryLabel(row.category)}　${row.minutes} 分钟 · ${row.sessions} 次',
                              ),
                            ),
                      ],
                    ),
                  ),
                  _Card(
                    title: '运动达成',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${fitness.sessionsCompleted} / ${fitness.targetSessions} 次 · '
                          '${fitness.totalMinutes} 分钟 · 达成率 ${(fitness.achievementRate * 100).round()}%',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: fitness.achievementRate.clamp(0, 1),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}
