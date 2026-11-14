import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:teacher_time_manager/domain/services/editor_drafts.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';

class CustomTaskDraft {
  const CustomTaskDraft({
    required this.typeLabel,
    required this.title,
    required this.color,
    required this.once,
    required this.date,
    required this.startTime,
    required this.dates,
    required this.durationMinutes,
    required this.notes,
  });

  final String typeLabel;
  final String title;
  final String color;
  final bool once;
  final String date;
  final String startTime;
  final List<String> dates;
  final int durationMinutes;
  final String notes;
}

class CustomTaskFormEditor extends StatefulWidget {
  const CustomTaskFormEditor({
    super.key,
    required this.typeLabels,
    this.existing,
    this.clock = const SystemAppClock(),
    this.holidaysForYear,
    this.onChanged,
    this.rememberDraft = false,
  });

  final List<String> typeLabels;
  final CustomTask? existing;
  final AppClock clock;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;
  final VoidCallback? onChanged;
  final bool rememberDraft;

  @override
  State<CustomTaskFormEditor> createState() => CustomTaskFormEditorState();
}

class CustomTaskFormEditorState extends State<CustomTaskFormEditor> {
  static _CustomTaskQuickMemory? _last;
  static _CustomTaskQuickMemory? _open;
  static EditorDrafts? _drafts;
  Timer? _draftTimer;
  String? _lastSavedDraft;
  void _persistDraft() {
    if(!widget.rememberDraft || widget.existing!=null || _drafts==null) return;
    final value=_capture().toJson(), encoded=jsonEncode(_capture().toJson());
    if(encoded==_lastSavedDraft) return;
    try {_drafts!.save('quick.custom',value);_lastSavedDraft=encoded;} catch (_) {}
  }

  static void beginSession({EditorDrafts? drafts}) {
    _drafts=drafts;
    if(drafts!=null) {
      final saved=drafts.read('quick.custom');
      _last=saved==null?null:_CustomTaskQuickMemory.fromJson(saved);
    }
    _open = _last;
  }

  static void endSession() {
    _last = _open ?? _last;
    _open = _last;
  }

  late final TextEditingController _typeLabel;
  late final TextEditingController _title;
  late final TextEditingController _duration;
  late final TextEditingController _notes;
  late String _color;
  var _once = true;
  late String _date;
  late String _startTime;
  late List<String> _dates;
  String? error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final now = widget.clock.now();
    final memory = widget.rememberDraft && existing == null
        ? (_open ?? _last)
        : null;
    _typeLabel = TextEditingController(
      text: existing?.typeLabel ??
          memory?.typeLabel ??
          (widget.typeLabels.isEmpty ? '' : widget.typeLabels.first),
    );
    _title = TextEditingController(text: existing?.title ?? memory?.title ?? '');
    _color = existing?.color ?? memory?.color ?? customTaskColorPresets.first;
    _once = memory?.once ?? true;
    if (existing != null) {
      final start = DateTime.tryParse(existing.scheduledAt)?.toLocal() ?? now;
      _date = toLocalDateString(start);
      _startTime = formatHm(start);
      _duration = TextEditingController(text: '${existing.durationMinutes}');
      _notes = TextEditingController(text: existing.notes);
      _dates = [_date];
    } else {
      _date = memory?.date ?? toLocalDateString(now);
      _startTime = memory?.startTime ?? nextDetailedTimeSlot(now, 1);
      _duration = TextEditingController(text: memory?.duration ?? '60');
      _notes = TextEditingController(text: memory?.notes ?? '');
      _dates = [...?memory?.dates];
    }
    _draftTimer=Timer.periodic(const Duration(milliseconds:800),(_)=>_persistDraft());
  }

  _CustomTaskQuickMemory _capture() {
    return _CustomTaskQuickMemory(
      typeLabel: _typeLabel.text,
      title: _title.text,
      color: _color,
      once: _once,
      date: _date,
      startTime: _startTime,
      dates: [..._dates],
      duration: _duration.text,
      notes: _notes.text,
    );
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _persistDraft();
    if (widget.rememberDraft && widget.existing == null) {
      _open = _capture();
      _last = _open;
    }
    _typeLabel.dispose();
    _title.dispose();
    _duration.dispose();
    _notes.dispose();
    super.dispose();
  }

  (bool isBatch, int count) peekDatesCount() =>
      (!_once && widget.existing == null, _dates.length);

  /// 从周/月视图点选日期：单次改日期；批量则加入（已有则忽略）。
  void applyPickedDate(String date) {
    final normalized = date.trim();
    if (normalized.isEmpty) return;
    setState(() {
      if (_once || widget.existing != null) {
        _date = normalized;
      } else if (!_dates.contains(normalized)) {
        _dates = [..._dates, normalized]..sort();
      }
      error = null;
    });
    widget.onChanged?.call();
  }

  CustomTaskDraft? validate() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => error = '请填写任务标题');
      return null;
    }
    final duration = int.tryParse(_duration.text.trim()) ?? 0;
    if (duration <= 0) {
      setState(() => error = '时长须大于 0 分钟');
      return null;
    }
    final once = _once || widget.existing != null;
    if (once) {
      final dateError = dateOnlyError(_date);
      final timeError = hhmmError(_startTime);
      if (dateError != null) {
        setState(() => error = dateError);
        return null;
      }
      if (timeError != null) {
        setState(() => error = timeError);
        return null;
      }
    } else if (_dates.isEmpty) {
      setState(() => error = '请至少选择一个日期');
      return null;
    } else {
      final timeError = hhmmError(_startTime);
      if (timeError != null) {
        setState(() => error = timeError);
        return null;
      }
    }
    setState(() => error = null);
    return CustomTaskDraft(
      typeLabel: _typeLabel.text.trim(),
      title: title,
      color: _color,
      once: once,
      date: _date,
      startTime: requireValidHhmm(_startTime),
      dates: _dates,
      durationMinutes: duration,
      notes: _notes.text.trim(),
    );
  }

  Future<void> _pickCustomColor() async {
    final controller = TextEditingController(text: _color);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自定义颜色'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: '#RRGGBB',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    setState(() => _color = value.startsWith('#') ? value : '#$value');
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          ),
        TextField(
          controller: _typeLabel,
          decoration: InputDecoration(
            labelText: '任务类型',
            hintText: '如健身、学习、阅读（可留空）',
            border: const OutlineInputBorder(),
          ),
        ),
        if (widget.typeLabels.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final label in widget.typeLabels)
                ActionChip(
                  label: Text(
                    label,
                    style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w600),
                  ),
                  backgroundColor: const Color(0xFFE2E8F0),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  onPressed: () {
                    _typeLabel.text = label;
                    setState(() {});
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: '任务标题',
            hintText: '必填',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        const Text('任务颜色', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final color in customTaskColorPresets)
              GestureDetector(
                onTap: () => setState(() => _color = color),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: _hexColor(color),
                    border: Border.all(
                      color: _color.toLowerCase() == color ? Colors.black : Colors.transparent,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            Tooltip(
              message: '自定义颜色',
              child: InkWell(
                onTap: _pickCustomColor,
                child: Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _hexColor(_color),
                    border: Border.all(color: Colors.black26),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Icon(Icons.colorize, size: 14, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
        if (!editing) ...[
          const SizedBox(height: 12),
          const Text('排布方式', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return const Color(0xFF134E4A);
                }
                return const Color(0xFF334155);
              }),
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return const Color(0xFFDCE8E4);
                }
                return const Color(0xFFF1F5F9);
              }),
            ),
            segments: const [
              ButtonSegment(value: true, label: Text('单次 · 一天')),
              ButtonSegment(value: false, label: Text('指定日期 · 批量生成')),
            ],
            selected: {_once},
            onSelectionChanged: (value) {
              setState(() => _once = value.first);
              widget.onChanged?.call();
            },
          ),
        ],
        const SizedBox(height: 12),
        if (_once || editing) ...[
          AppDateField(
            label: '日期',
            value: _date,
            onChanged: (value) => setState(() => _date = value),
          ),
          const SizedBox(height: 8),
          AppTimeField(
            label: '开始时间',
            value: _startTime,
            onChanged: (value) => setState(() => _startTime = value),
          ),
        ] else ...[
          AppTimeField(
            label: '开始时刻',
            value: _startTime,
            onChanged: (value) => setState(() => _startTime = value),
          ),
          const SizedBox(height: 8),
          const Text(
            '所选日期将各生成一条独立任务；不保留周期排课规则。时间按分钟设置（与辅导半小时排课区分）。',
            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 8),
          ScheduleDatesPicker(
            value: _dates,
            holidaysForYear: widget.holidaysForYear,
            onChanged: (value) {
              setState(() => _dates = value);
              widget.onChanged?.call();
            },
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _duration,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: '时长（分钟）',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: '备注（可选）',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

Color _hexColor(String hex) {
  return Color(int.tryParse(hex.replaceFirst('#', '0xFF')) ?? 0xFF22C55E);
}

class CustomTaskFormDialog extends StatefulWidget {
  const CustomTaskFormDialog({
    super.key,
    required this.typeLabels,
    this.existing,
    this.clock = const SystemAppClock(),
    this.holidaysForYear,
  });

  final List<String> typeLabels;
  final CustomTask? existing;
  final AppClock clock;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;

  @override
  State<CustomTaskFormDialog> createState() => _CustomTaskFormDialogState();
}

class _CustomTaskFormDialogState extends State<CustomTaskFormDialog> {
  final _formKey = GlobalKey<CustomTaskFormEditorState>();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新增自定义任务' : '编辑自定义任务'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: CustomTaskFormEditor(
            key: _formKey,
            typeLabels: widget.typeLabels,
            existing: widget.existing,
            clock: widget.clock,
            holidaysForYear: widget.holidaysForYear,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            final draft = _formKey.currentState?.validate();
            if (draft != null) Navigator.pop(context, draft);
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

List<String> saveCustomTaskDraft({
  required CustomTaskService service,
  required CustomTaskDraft draft,
  CustomTask? existing,
}) {
  if (existing != null || draft.once) {
    final task = service.upsert(
      id: existing?.id,
      typeLabel: draft.typeLabel,
      title: draft.title,
      color: draft.color,
      scheduledAt: combineLocalDateAndTime(draft.date, draft.startTime),
      durationMinutes: draft.durationMinutes,
      notes: draft.notes,
      status: existing?.status ?? CustomTaskStatus.planned,
    );
    return [task.id];
  }
  final created = service.createOnDates(
    typeLabel: draft.typeLabel,
    title: draft.title,
    color: draft.color,
    dates: draft.dates,
    startTime: draft.startTime,
    durationMinutes: draft.durationMinutes,
    notes: draft.notes,
  );
  return [for (final task in created) task.id];
}

Future<void> showCustomTaskForm({
  required BuildContext context,
  required CustomTaskService service,
  required List<String> typeLabels,
  CustomTask? existing,
  AppClock clock = const SystemAppClock(),
  Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear,
}) async {
  final result = await showDialog<CustomTaskDraft>(
    context: context,
    builder: (context) => CustomTaskFormDialog(
      typeLabels: typeLabels,
      existing: existing,
      clock: clock,
      holidaysForYear: holidaysForYear,
    ),
  );
  if (result == null) return;
  saveCustomTaskDraft(service: service, draft: result, existing: existing);
}

class _CustomTaskQuickMemory {
  Map<String,dynamic> toJson()=>{'typeLabel':typeLabel,'title':title,'color':color,'once':once,'date':date,'startTime':startTime,'dates':dates,'duration':duration,'notes':notes};
  factory _CustomTaskQuickMemory.fromJson(Map<String,dynamic> v)=>_CustomTaskQuickMemory(
    typeLabel:v['typeLabel'] as String,title:v['title'] as String,color:v['color'] as String,once:v['once'] as bool,
    date:v['date'] as String,startTime:v['startTime'] as String,dates:List<String>.from(v['dates'] as List),duration:v['duration'] as String,notes:v['notes'] as String);
  const _CustomTaskQuickMemory({
    required this.typeLabel,
    required this.title,
    required this.color,
    required this.once,
    required this.date,
    required this.startTime,
    required this.dates,
    required this.duration,
    required this.notes,
  });

  final String typeLabel;
  final String title;
  final String color;
  final bool once;
  final String date;
  final String startTime;
  final List<String> dates;
  final String duration;
  final String notes;
}
