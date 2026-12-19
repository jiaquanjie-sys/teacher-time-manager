import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/stats_center_service.dart';
import 'package:teacher_time_manager/domain/services/stats_report_service.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_dashboard.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_detail_view.dart';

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
  final _scroll = ScrollController();
  final _center = const StatsCenterService();
  late final StatsReportService _reports;
  late final AgendaRepository _agenda;
  late final UserSettingsRepository _settings;

  var _dimension = StatsCenterDimension.overview;
  var _period = StatsCenterPeriodKind.month;
  var _loading = true;
  String? _error;
  StatsCenterSource? _source;
  StudyReport? _study;
  FitnessReport? _fitness;
  StatsDetailTarget? _detail;
  var _savedOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _agenda = AgendaRepository(widget.database, salaryWritePolicy: OfficialSalaryWritePolicy(widget.database));
    _settings = UserSettingsRepository(widget.database);
    _reports = StatsReportService(
      agenda: _agenda,
      settings: _settings,
      source: StatsSourceRepository(widget.database),
    );
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  StatsPeriod get _extraPeriod {
    final kind = switch (_period) {
      StatsCenterPeriodKind.week => StatsPeriodKind.week,
      StatsCenterPeriodKind.month => StatsPeriodKind.month,
      StatsCenterPeriodKind.year => StatsPeriodKind.year,
      StatsCenterPeriodKind.all => StatsPeriodKind.all,
    };
    return StatsPeriod(kind: kind, anchor: widget.clock.now());
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final classes = _agenda.listClasses();
      final institutions = _agenda.listSalaryInstitutions();
      final institutionMap = institutionById(institutions);
      final source = StatsCenterSource(
        classes: classes,
        institutions: institutions,
        sessions: _agenda.listSessions(),
        records: RulesFramework.withRulesRecords(
          widget.database,
          _agenda.listSalaryRecords(),
        ),
        schedules: _agenda.listSchedules(),
        sessionInstitutionIds: _agenda.listSessionInstitutionIds(),
        now: widget.clock.now(),
        semester: _settings.activeSemester(),
        rulesClassIds: {
          for (final item in classes)
            if (institutionMap[item.institutionId]?.rulesMode == true) item.id,
        },
      );
      StudyReport? study;
      FitnessReport? fitness;
      try {
        study = _reports.buildStudyReport(_extraPeriod);
        fitness = _reports.buildFitnessReport(_extraPeriod);
      } catch (_) {
        study = null;
        fitness = null;
      }
      if (!mounted) return;
      setState(() {
        _source = source;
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

  StatsCenterBundle? _bundleFor(StatsDetailTarget? focus) {
    final source = _source;
    if (source == null) return null;
    return _center.build(source: source, kind: _period, focus: focus);
  }

  void _openDetail(StatsDetailTarget target) {
    _savedOffset = _scroll.hasClients ? _scroll.offset : 0;
    setState(() => _detail = target);
  }

  void _closeDetail() {
    setState(() => _detail = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(_savedOffset.clamp(0, max));
    });
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final bundle = _bundleFor(detail);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null || bundle == null) {
      return Center(child: Text(_error ?? '统计暂时无法计算'));
    }
    if (detail != null) {
      return StatsDetailView(
        bundle: bundle,
        target: detail,
        onBack: _closeDetail,
      );
    }
    final study = _study;
    final fitness = _fitness;
    return StatsDashboard(
      bundle: bundle,
      dimension: _dimension,
      period: _period,
      scrollController: _scroll,
      onDimension: (value) => setState(() => _dimension = value),
      onPeriod: (value) => setState(() {
        _period = value;
        try {
          _study = _reports.buildStudyReport(_extraPeriod);
          _fitness = _reports.buildFitnessReport(_extraPeriod);
        } catch (_) {
          _study = null;
          _fitness = null;
        }
      }),
      onOpen: _openDetail,
      onExport: () {
        CloudAccountScope.requestDataExport(context, '导出辅导薪资与账号资料');
      },
      footer: study == null || fitness == null
          ? const SizedBox.shrink()
          : _StudyFitnessSlot(study: study, fitness: fitness, period: _period),
    );
  }
}

class _StudyFitnessSlot extends StatelessWidget {
  const _StudyFitnessSlot({
    required this.study,
    required this.fitness,
    required this.period,
  });

  final StudyReport study;
  final FitnessReport fitness;
  final StatsCenterPeriodKind period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('学习与运动', style: theme.textTheme.titleMedium),
            Text(
              '先留在统计页底部，位置以后再定。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '学习 ${study.totalMinutes} 分钟 · 日均 ${study.averageDailyMinutes} 分钟 · '
              '已完成项目 ${study.projectsCompleted} · 逾期 ${study.projectsOverdue}',
            ),
            if (study.byCategory.isEmpty)
              const Text('暂无学习记录')
            else
              for (final row in study.byCategory)
                Text(
                  '${studyCategoryLabel(row.category)} ${row.minutes} 分钟 · ${row.sessions} 次',
                ),
            const SizedBox(height: 8),
            Text(
              period == StatsCenterPeriodKind.week
                  ? '运动 ${fitness.sessionsCompleted} / ${fitness.targetSessions} 次 · '
                      '${fitness.totalMinutes} 分钟 · 达成率 ${(fitness.achievementRate * 100).round()}%'
                  : '运动 ${fitness.sessionsCompleted} 次 · ${fitness.totalMinutes} 分钟。'
                      '周目标不换算到本年或全部。',
            ),
          ],
        ),
      ),
    );
  }
}

