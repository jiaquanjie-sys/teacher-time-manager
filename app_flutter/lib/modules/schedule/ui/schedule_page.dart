import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/files/picked_file_bytes.dart';
import 'package:teacher_time_manager/data/files/spreadsheet_matrix.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/location_label.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_import.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/modules/home/ui/app_color_picker_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/import_tasks/ui/schedule_excel_import_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/license_panel.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
  });

  final Database database;
  final AppClock clock;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  late final AgendaRepository _repo;
  late final SchoolScheduleService _service;
  late final ScheduleExcelImportService _excelImport;

  var _loading = true;
  String? _error;
  String _toast = '';

  Semester? _semester;
  int? _currentTeachingWeek;
  var _selectedWeek = 1;
  List<Course> _courses = const [];
  Map<String, int> _entryCounts = const {};
  List<ScheduleEntryWithCourse> _weekEntries = const [];
  List<ScheduleEntryWithCourse> _todayEntries = const [];
  var _showImport = false;
  var _importBusy = false;
  String? _importFileName;
  ScheduleImportPreview? _importPreview;

  @override
  void initState() {
    super.initState();
    _repo = AgendaRepository(widget.database, salaryWritePolicy: OfficialSalaryWritePolicy(widget.database));
    _service = SchoolScheduleService(_repo, clock: widget.clock);
    _excelImport = ScheduleExcelImportService(
      schedule: _service,
      settings: UserSettingsRepository(widget.database),
    );
    _bootstrapSelectedWeek();
    _reload();
  }

  void _bootstrapSelectedWeek() {
    final week = _service.currentTeachingWeek();
    if (week != null) {
      _selectedWeek = week;
    }
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final semester = _service.activeSemester;
      final currentWeek = _service.currentTeachingWeek();
      var selected = _selectedWeek;
      if (semester != null) {
        if (selected < 1 || selected > semester.totalTeachingWeeks) {
          selected = currentWeek ?? 1;
        }
      } else {
        selected = 1;
      }
      final courses = _service.listCourses();
      final counts = _service.courseEntryCounts();
      final weekEntries =
          semester == null ? <ScheduleEntryWithCourse>[] : _service.getScheduleForWeek(selected);
      final today = _service.getScheduleForDate(widget.clock.now());
      if (!mounted) return;
      setState(() {
        _semester = semester;
        _currentTeachingWeek = currentWeek;
        _selectedWeek = selected;
        _courses = courses;
        _entryCounts = counts;
        _weekEntries = weekEntries;
        _todayEntries = today;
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

  Future<void> _loadWeekOnly() async {
    if (_semester == null) {
      setState(() => _weekEntries = const []);
      return;
    }
    setState(() {
      _weekEntries = _service.getScheduleForWeek(_selectedWeek);
    });
  }

  void _showToast(String message) {
    setState(() => _toast = message);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      if (_toast == message) setState(() => _toast = '');
    });
  }

  Future<void> _pickScheduleExcel() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xls', 'xlsx'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null) return;
    setState(() {
      _importBusy = true;
      _showImport = true;
    });
    try {
      final bytes = await readPlatformFileBytes(file);
      final decoded = decodeSpreadsheetBytes(bytes);
      final preview = _excelImport.parseMatrix(
        decoded.matrix,
        sheetName: decoded.sheetName,
      );
      if (!mounted) return;
      setState(() {
        _importFileName = file.name;
        _importPreview = preview;
      });
    } catch (error) {
      _showToast(userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _importBusy = false);
    }
  }

  Future<ScheduleImportResult?> _confirmScheduleExcel(ScheduleImportMode mode) async {
    final preview = _importPreview;
    if (preview == null) return null;
    final services = AppServicesScope.maybeOf(context);
    if (services != null &&
        !await ensureLicenseCanWrite(context: context, license: services.license)) {
      return null;
    }
    try {
      setState(() => _importBusy = true);
      final result = _excelImport.importParsed(preview, mode: mode);
      if (!mounted) return result;
      setState(() => _importPreview = result.preview);
      if (result.entriesWritten > 0) {
        _showToast('导入完成：写入 ${result.entriesWritten} 条排课');
        await _reload();
      } else if (result.preview.errors.isNotEmpty) {
        _showToast(result.preview.errors.join('；'));
      } else {
        _showToast('未写入任何排课，请检查预览与冲突提示');
      }
      return result;
    } catch (error) {
      _showToast(userErrorMessage(error));
      return null;
    } finally {
      if (mounted) setState(() => _importBusy = false);
    }
  }

  Map<int, List<ScheduleEntryWithCourse>> get _entriesByDay {
    final map = <int, List<ScheduleEntryWithCourse>>{
      for (var day = 1; day <= 7; day++) day: [],
    };
    for (final entry in _weekEntries) {
      map.putIfAbsent(entry.dayOfWeek, () => []).add(entry);
    }
    for (final list in map.values) {
      list.sort((a, b) => a.startTime.compareTo(b.startTime));
    }
    return map;
  }

  Future<void> _openCourseForm({Course? existing}) async {
    final result = await showDialog<_CourseFormResult>(
      context: context,
      builder: (context) => _CourseFormDialog(existing: existing),
    );
    if (result == null) return;
    final services = AppServicesScope.maybeOf(context);
    if (services != null &&
        !await ensureLicenseCanWrite(context: context, license: services.license)) {
      return;
    }
    try {
      _service.upsertCourse(
        id: existing?.id,
        name: result.name,
        className: result.className,
        location: result.location,
        durationMinutes: result.durationMinutes,
        color: result.color,
      );
      _showToast('课程已保存');
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _deleteCourse(Course course) async {
    final refs = _entryCounts[course.id] ?? 0;
    final message = refs > 0
        ? '课程「${course.name}」已在 $refs 处排课。\n删除课程将同时删除这些排课，是否继续？'
        : '确定删除课程「${course.name}」？';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除课程'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      _service.deleteCourse(course.id, cascade: refs > 0);
      _showToast(refs > 0 ? '已删除课程及 $refs 条排课' : '课程已删除');
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _openEntryForm({
    ScheduleEntryWithCourse? existing,
    int? dayOfWeek,
  }) async {
    if (_courses.isEmpty) {
      _showToast('请先新建课程');
      return;
    }
    final result = await showDialog<_EntryFormResult>(
      context: context,
      builder: (context) => _EntryFormDialog(
        courses: _courses,
        existing: existing,
        initialDayOfWeek: dayOfWeek ?? existing?.dayOfWeek ?? 1,
      ),
    );
    if (result == null) return;
    final services = AppServicesScope.maybeOf(context);
    if (services != null &&
        !await ensureLicenseCanWrite(context: context, license: services.license)) {
      return;
    }
    try {
      _service.upsertScheduleEntry(
        id: existing?.id,
        teachingWeek: _selectedWeek,
        courseId: result.courseId,
        dayOfWeek: result.dayOfWeek,
        startTime: result.startTime,
        endTime: result.endTime,
        isCancelled: result.isCancelled,
        notes: result.notes,
      );
      _showToast('课表条目已保存');
      final counts = _service.courseEntryCounts();
      final week = _service.getScheduleForWeek(_selectedWeek);
      final today = _service.getScheduleForDate(widget.clock.now());
      setState(() {
        _entryCounts = counts;
        _weekEntries = week;
        _todayEntries = today;
      });
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _deleteEntry(ScheduleEntryWithCourse entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除排课'),
        content: Text('确定删除「${entry.courseName}」${entry.startTime}–${entry.endTime}？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      _service.deleteScheduleEntry(entry.id);
      _showToast('课表条目已删除');
      await _loadWeekOnly();
      setState(() {
        _entryCounts = _service.courseEntryCounts();
        _todayEntries = _service.getScheduleForDate(widget.clock.now());
      });
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alignmentWarning =
        _semester == null ? null : _service.weekAlignmentWarning(_selectedWeek);

    return ColoredBox(
      color: const Color(0xFFF4F7F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('课表', style: theme.textTheme.headlineSmall),
                          const SizedBox(height: 4),
                          Text(
                            '课程库与按教学周维护学校课表',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: _semester == null || _loading ? null : _pickScheduleExcel,
                      child: const Text('导入教务课表'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_toast.isNotEmpty)
            MaterialBanner(
              content: Text(_toast),
              actions: [
                TextButton(onPressed: () => setState(() => _toast = ''), child: const Text('关闭')),
              ],
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_semester == null)
            const Expanded(
              child: Center(
                child: Text('尚未设置当前学期，请先在设置中新建学期并设为当前学期。'),
              ),
            )
          else
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 300,
                    child: _CourseSidebar(
                      courses: _courses,
                      entryCounts: _entryCounts,
                      onCreate: () => _openCourseForm(),
                      onEdit: (course) => _openCourseForm(existing: course),
                      onDelete: _deleteCourse,
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _WeekToolbar(
                            semester: _semester!,
                            selectedWeek: _selectedWeek,
                            currentTeachingWeek: _currentTeachingWeek,
                            onWeekChanged: (week) async {
                              setState(() => _selectedWeek = week);
                              await _loadWeekOnly();
                            },
                            onJumpCurrent: () async {
                              if (_currentTeachingWeek == null) return;
                              setState(() => _selectedWeek = _currentTeachingWeek!);
                              await _loadWeekOnly();
                            },
                          ),
                          if (_showImport) ...[
                            const SizedBox(height: 8),
                            Expanded(
                              flex: 2,
                              child: SingleChildScrollView(
                                child: ScheduleExcelImportPanel(
                                  fileName: _importFileName,
                                  preview: _importPreview,
                                  busy: _importBusy,
                                  onPickFile: _pickScheduleExcel,
                                  onImport: _confirmScheduleExcel,
                                  onClose: () {
                                    setState(() {
                                      _showImport = false;
                                      _importPreview = null;
                                      _importFileName = null;
                                    });
                                  },
                                ),
                              ),
                            ),
                          ],
                          if (alignmentWarning != null) ...[
                            const SizedBox(height: 8),
                            Material(
                              color: const Color(0xFFFFF4E5),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(alignmentWarning),
                              ),
                            ),
                          ],
                          if (_todayEntries.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              '今日 ${_todayEntries.length} 节：'
                              '${_todayEntries.map((e) => '${e.startTime} ${e.courseName}').join(' · ')}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 12),
                          Expanded(
                            child: _WeekGrid(
                              entriesByDay: _entriesByDay,
                              onAdd: (day) => _openEntryForm(dayOfWeek: day),
                              onEdit: (entry) => _openEntryForm(existing: entry),
                              onDelete: _deleteEntry,
                            ),
                          ),
                        ],
                      ),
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

class _CourseSidebar extends StatelessWidget {
  const _CourseSidebar({
    required this.courses,
    required this.entryCounts,
    required this.onCreate,
    required this.onEdit,
    required this.onDelete,
  });

  final List<Course> courses;
  final Map<String, int> entryCounts;
  final VoidCallback onCreate;
  final ValueChanged<Course> onEdit;
  final ValueChanged<Course> onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Text('课程库', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                FilledButton(onPressed: onCreate, child: const Text('新建')),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: courses.isEmpty
                ? const Center(child: Text('暂无课程，请先新建。'))
                : ListView.builder(
                    itemCount: courses.length,
                    itemBuilder: (context, index) {
                      final course = courses[index];
                      final count = entryCounts[course.id] ?? 0;
                      final color = _parseColor(course.color);
                      return ListTile(
                        leading: Container(
                          width: 8,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        title: Text(course.name),
                        subtitle: Text(
                          '${course.className.isEmpty ? '—' : course.className} · '
                          '${course.location.isEmpty ? '—' : course.location} · '
                          '${course.durationMinutes} 分钟'
                          '${count > 0 ? ' · 已排课 $count 处' : ''}',
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'edit') onEdit(course);
                            if (value == 'delete') onDelete(course);
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(value: 'edit', child: Text('编辑')),
                            PopupMenuItem(value: 'delete', child: Text('删除')),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _WeekToolbar extends StatelessWidget {
  const _WeekToolbar({
    required this.semester,
    required this.selectedWeek,
    required this.currentTeachingWeek,
    required this.onWeekChanged,
    required this.onJumpCurrent,
  });

  final Semester semester;
  final int selectedWeek;
  final int? currentTeachingWeek;
  final ValueChanged<int> onWeekChanged;
  final VoidCallback onJumpCurrent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text('教学周', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(width: 12),
        DropdownButton<int>(
          value: selectedWeek.clamp(1, semester.totalTeachingWeeks),
          items: [
            for (var week = 1; week <= semester.totalTeachingWeeks; week++)
              DropdownMenuItem(
                value: week,
                child: Text(
                  '第 $week 周'
                  '${currentTeachingWeek == week ? '（本周）' : ''}',
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) onWeekChanged(value);
          },
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: currentTeachingWeek == null ? null : onJumpCurrent,
          child: const Text('跳到本周'),
        ),
        const Spacer(),
        Text(
          '${semester.name} · 共 ${semester.totalTeachingWeeks} 周',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _WeekGrid extends StatelessWidget {
  const _WeekGrid({
    required this.entriesByDay,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<int, List<ScheduleEntryWithCourse>> entriesByDay;
  final ValueChanged<int> onAdd;
  final ValueChanged<ScheduleEntryWithCourse> onEdit;
  final ValueChanged<ScheduleEntryWithCourse> onDelete;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: 7,
      itemBuilder: (context, index) {
        final day = index + 1;
        final entries = entriesByDay[day] ?? const [];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      dayOfWeekLabel(day),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => onAdd(day),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('添加'),
                    ),
                  ],
                ),
                if (entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('无课'),
                  )
                else
                  for (final entry in entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${entry.startTime}–${entry.endTime}  ${entry.courseName}'
                        '${entry.isCancelled ? '（停课）' : ''}',
                      ),
                      subtitle: Text(
                        formatSchoolPlaceLine(entry.location, entry.className).isEmpty
                            ? (entry.notes.isEmpty ? '—' : entry.notes)
                            : formatSchoolPlaceLine(entry.location, entry.className),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '编辑',
                            onPressed: () => onEdit(entry),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: '删除',
                            onPressed: () => onDelete(entry),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CourseFormResult {
  const _CourseFormResult({
    required this.name,
    required this.className,
    required this.location,
    required this.durationMinutes,
    required this.color,
  });

  final String name;
  final String className;
  final String location;
  final int durationMinutes;
  final String color;
}

class _CourseFormDialog extends StatefulWidget {
  const _CourseFormDialog({this.existing});

  final Course? existing;

  @override
  State<_CourseFormDialog> createState() => _CourseFormDialogState();
}

class _CourseFormDialogState extends State<_CourseFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _className;
  late final TextEditingController _location;
  late int _duration;
  late String _color;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _className = TextEditingController(text: existing?.className ?? '');
    _location = TextEditingController(text: existing?.location ?? '');
    _duration = existing?.durationMinutes ?? 45;
    _color = existing?.color ?? '#3b82f6';
  }

  @override
  void dispose() {
    _name.dispose();
    _className.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新建课程' : '编辑课程'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: '名称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _className,
              decoration: const InputDecoration(
                labelText: '班级',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _location,
              decoration: const InputDecoration(
                labelText: '教室',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: _duration,
              decoration: const InputDecoration(
                labelText: '时长（分钟）',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 45, child: Text('45')),
                DropdownMenuItem(value: 90, child: Text('90')),
                DropdownMenuItem(value: 135, child: Text('135')),
                DropdownMenuItem(value: 30, child: Text('30')),
                DropdownMenuItem(value: 60, child: Text('60')),
                DropdownMenuItem(value: 120, child: Text('120')),
                DropdownMenuItem(value: 180, child: Text('180')),
              ],
              onChanged: (value) => setState(() => _duration = value ?? 45),
            ),
            const SizedBox(height: 8),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: '颜色',
                border: OutlineInputBorder(),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: parseHexColor(_color) ?? const Color(0xFF3B82F6),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _color,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final picked = await showAppColorPicker(
                        context: context,
                        title: '选择课程颜色',
                        initialHex: _color,
                        fallback: const Color(0xFF3B82F6),
                      );
                      if (picked?.hex == null) return;
                      setState(() => _color = picked!.hex!);
                    },
                    child: const Text('调色盘'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            Navigator.pop(
              context,
              _CourseFormResult(
                name: _name.text,
                className: _className.text,
                location: _location.text,
                durationMinutes: _duration,
                color: _color,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _EntryFormResult {
  const _EntryFormResult({
    required this.courseId,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.isCancelled,
    required this.notes,
  });

  final String courseId;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final bool isCancelled;
  final String notes;
}

class _EntryFormDialog extends StatefulWidget {
  const _EntryFormDialog({
    required this.courses,
    this.existing,
    required this.initialDayOfWeek,
  });

  final List<Course> courses;
  final ScheduleEntryWithCourse? existing;
  final int initialDayOfWeek;

  @override
  State<_EntryFormDialog> createState() => _EntryFormDialogState();
}

class _EntryFormDialogState extends State<_EntryFormDialog> {
  late String _courseId;
  late int _dayOfWeek;
  late String _start;
  late int _duration;
  late bool _cancelled;
  late final TextEditingController _notes;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _courseId = existing?.courseId ?? widget.courses.first.id;
    _dayOfWeek = widget.initialDayOfWeek;
    _start = existing?.startTime ?? '08:00';
    _duration = existing == null
        ? (widget.courses.firstWhere((c) => c.id == _courseId).durationMinutes)
        : diffMinutesHhmm(existing.startTime, existing.endTime);
    if (_duration < 30) _duration = 45;
    _cancelled = existing?.isCancelled ?? false;
    _notes = TextEditingController(text: existing?.notes ?? '');
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = addMinutesToHhmm(_start, _duration);
    return AlertDialog(
      title: Text(widget.existing == null ? '添加课表条目' : '编辑课表条目'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: _courseId,
                decoration: const InputDecoration(
                  labelText: '课程',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final course in widget.courses)
                    DropdownMenuItem(value: course.id, child: Text(course.name)),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _courseId = value;
                    final course = widget.courses.firstWhere((c) => c.id == value);
                    if (widget.existing == null) {
                      _duration = course.durationMinutes;
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _dayOfWeek,
                decoration: const InputDecoration(
                  labelText: '星期',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (var day = 1; day <= 7; day++)
                    DropdownMenuItem(value: day, child: Text(dayOfWeekLabel(day))),
                ],
                onChanged: (value) => setState(() => _dayOfWeek = value ?? 1),
              ),
              const SizedBox(height: 8),
              AppTimeField(
                label: '开始时间',
                value: _start,
                onChanged: (value) => setState(() => _start = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: const [30, 45, 60, 90, 120, 135, 180].contains(_duration)
                    ? _duration
                    : 45,
                decoration: const InputDecoration(
                  labelText: '时长（分钟）',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 30, child: Text('30')),
                  DropdownMenuItem(value: 45, child: Text('45')),
                  DropdownMenuItem(value: 60, child: Text('60')),
                  DropdownMenuItem(value: 90, child: Text('90')),
                  DropdownMenuItem(value: 120, child: Text('120')),
                  DropdownMenuItem(value: 135, child: Text('135')),
                  DropdownMenuItem(value: 180, child: Text('180')),
                ],
                onChanged: (value) => setState(() => _duration = value ?? 45),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('结束时间 $end'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('停课（不参与冲突与下一节课）'),
                value: _cancelled,
                onChanged: (value) => setState(() => _cancelled = value ?? false),
              ),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(
                  labelText: '备注',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            try {
              final start = requireValidHhmm(_start);
              Navigator.pop(
                context,
                _EntryFormResult(
                  courseId: _courseId,
                  dayOfWeek: _dayOfWeek,
                  startTime: start,
                  endTime: addMinutesToHhmm(start, _duration),
                  isCancelled: _cancelled,
                  notes: _notes.text,
                ),
              );
            } on AppException catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(userErrorMessage(error))),
              );
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Color _parseColor(String raw) {
  final text = raw.trim();
  if (text.startsWith('#') && text.length == 7) {
    final value = int.tryParse(text.substring(1), radix: 16);
    if (value != null) return Color(0xFF000000 | value);
  }
  return const Color(0xFF3B82F6);
}
