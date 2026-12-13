import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:teacher_time_manager/domain/services/editor_drafts.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/modules/home/ui/app_color_picker_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/quick_card_style.dart';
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
    this.salaryAmount,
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
  final double? salaryAmount;
}

class CustomTaskFormEditor extends StatefulWidget {
  const CustomTaskFormEditor({
    super.key,
    required this.typeLabels,
    this.service,
    this.existing,
    this.clock = const SystemAppClock(),
    this.holidaysForYear,
    this.onChanged,
    this.onOpenCommonTasks,
    this.rememberDraft = false,
  });

  final List<String> typeLabels;
  final CustomTaskService? service;
  final CustomTask? existing;
  final AppClock clock;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;
  final VoidCallback? onChanged;
  final VoidCallback? onOpenCommonTasks;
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
  late final TextEditingController _salary;
  late final TextEditingController _notes;
  late String _color;
  var _once = true;
  late String _date;
  late String _startTime;
  late List<String> _dates;
  late List<CommonTaskType> _managedTypes;
  late List<CommonTaskColor> _managedColors;
  String? error;

  void _reloadManaged() {
    final service = widget.service;
    if (service == null) {
      _managedTypes = [
        for (var i = 0; i < widget.typeLabels.length; i++)
          CommonTaskType(id: 'label-$i', label: widget.typeLabels[i], sortOrder: i),
      ];
      _managedColors = [
        for (var i = 0; i < customTaskColorPresets.length; i++)
          CommonTaskColor(id: 'preset-$i', color: customTaskColorPresets[i], sortOrder: i),
      ];
      return;
    }
    _managedTypes = service.listCommonTypes();
    if (_managedTypes.isEmpty) {
      _managedTypes = [
        for (var i = 0; i < widget.typeLabels.length; i++)
          CommonTaskType(id: 'label-$i', label: widget.typeLabels[i], sortOrder: i),
      ];
    }
    _managedColors = service.listCommonColors();
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final now = widget.clock.now();
    final memory = widget.rememberDraft && existing == null
        ? (_open ?? _last)
        : null;
    _reloadManaged();
    _typeLabel = TextEditingController(
      text: existing?.typeLabel ??
          memory?.typeLabel ??
          (_managedTypes.isEmpty ? '' : _managedTypes.first.label),
    );
    _title = TextEditingController(text: existing?.title ?? memory?.title ?? '');
    _color = existing?.color ??
        memory?.color ??
        (_managedColors.isNotEmpty
            ? _managedColors.first.color
            : customTaskColorPresets.first);
    _once = memory?.once ?? true;
    if (existing != null) {
      final start = DateTime.tryParse(existing.scheduledAt)?.toLocal() ?? now;
      _date = toLocalDateString(start);
      _startTime = formatHm(start);
      _duration = TextEditingController(text: '${existing.durationMinutes}');
      _salary = TextEditingController(
        text: existing.payableSalary > 0
            ? existing.payableSalary.toStringAsFixed(2)
            : '',
      );
      _notes = TextEditingController(text: existing.notes);
      _dates = [_date];
    } else {
      _date = memory?.date ?? toLocalDateString(now);
      _startTime = memory?.startTime ?? nextDetailedTimeSlot(now, 1);
      _duration = TextEditingController(text: memory?.duration ?? '60');
      _salary = TextEditingController(text: memory?.salary ?? '');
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
      salary: _salary.text,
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
    _salary.dispose();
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
    double? salary;
    try {
      salary = normalizeTaskSalary(
        _salary.text.trim().isEmpty ? null : double.tryParse(_salary.text.trim()),
      );
      if (_salary.text.trim().isNotEmpty && salary == null && double.tryParse(_salary.text.trim()) == null) {
        setState(() => error = '任务薪资须为非负金额');
        return null;
      }
    } on AppException catch (error) {
      setState(() => this.error = error.message);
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
      salaryAmount: salary,
    );
  }

  Future<void> _pickCustomColor() async {
    final picked = await showAppColorPicker(
      context: context,
      title: '选择任务颜色',
      initialHex: _color,
    );
    final raw = picked?.hex?.trim();
    if (raw == null || raw.isEmpty) return;
    final normalized = raw.startsWith('#') ? raw : '#$raw';
    setState(() => _color = normalized);
    final service = widget.service;
    if (service != null) {
      try {
        service.addCommonColor(normalized);
        _reloadManaged();
        setState(() {});
      } catch (_) {}
    }
  }

  void _deleteType(CommonTaskType item) {
    final service = widget.service;
    if (service == null) return;
    if (item.id.startsWith('label-')) {
      // 尚未落库的展示项：写入后再删，或仅从界面忽略。
      return;
    }
    service.deleteCommonType(item.id);
    _reloadManaged();
    if (_typeLabel.text.trim() == item.label) {
      _typeLabel.text = _managedTypes.isEmpty ? '' : _managedTypes.first.label;
    }
    setState(() {});
  }

  void _deleteColor(CommonTaskColor item) {
    final service = widget.service;
    if (service == null) return;
    if (item.id.startsWith('preset-') || item.id.startsWith('fallback-')) {
      // 把该色正式写入常用色后再允许删除：先落库。
      try {
        final saved = service.addCommonColor(item.color);
        service.deleteCommonColor(saved.id);
      } catch (_) {}
      _reloadManaged();
      if (_color.toLowerCase() == item.color.toLowerCase()) {
        _color = _managedColors.isNotEmpty
            ? _managedColors.first.color
            : customTaskColorPresets.first;
      }
      setState(() {});
      return;
    }
    service.deleteCommonColor(item.id);
    _reloadManaged();
    if (_color.toLowerCase() == item.color.toLowerCase()) {
      _color = _managedColors.isNotEmpty
          ? _managedColors.first.color
          : customTaskColorPresets.first;
    }
    setState(() {});
  }

  Future<String?> _promptLabel({
    required String title,
    String initial = '',
    String confirm = '确定',
  }) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '类型名称'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> _addType() async {
    final service = widget.service;
    if (service == null) return;
    final label = await _promptLabel(title: '添加常用类型', confirm: '添加');
    if (label == null) return;
    try {
      service.addCommonType(label);
      _typeLabel.text = label;
      _reloadManaged();
      setState(() {});
    } catch (error) {
      setState(() => this.error = '$error'.replaceFirst('AppException: ', ''));
    }
  }

  Future<void> _editType(CommonTaskType item) async {
    final service = widget.service;
    if (service == null) return;
    final label = await _promptLabel(
      title: '编辑类型',
      initial: item.label,
      confirm: '保存',
    );
    if (label == null || label == item.label) return;
    try {
      if (!item.id.startsWith('label-')) {
        service.deleteCommonType(item.id);
      }
      service.addCommonType(label);
      if (_typeLabel.text.trim() == item.label) {
        _typeLabel.text = label;
      }
      _reloadManaged();
      setState(() {});
    } catch (error) {
      setState(() => this.error = '$error'.replaceFirst('AppException: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final palette = QuickPalette(Theme.of(context));
    final selectedType = _typeLabel.text.trim();
    final canManage = widget.service != null;
    const gap = SizedBox(height: 10);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: TextStyle(color: palette.error, fontSize: 12)),
          ),
        QuickLabeledField(
          icon: Icons.sell_outlined,
          label: '任务类型',
          child: TextField(
            controller: _typeLabel,
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(
              hintText: '输入或点选下方常用类型',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (_managedTypes.isNotEmpty || canManage) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final item in _managedTypes)
                _ManagedTypeChip(
                  label: item.label,
                  selected: selectedType == item.label,
                  canManage: canManage,
                  onTap: () {
                    _typeLabel.text = item.label;
                    setState(() {});
                  },
                  onEdit: () => _editType(item),
                  onDelete: () => _deleteType(item),
                ),
              if (canManage)
                Tooltip(
                  message: '新增类型',
                  child: InkWell(
                    onTap: _addType,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: palette.border),
                        color: palette.fieldFill,
                      ),
                      child: Icon(Icons.add, size: 16, color: palette.ink),
                    ),
                  ),
                ),
            ],
          ),
        ],
        gap,
        QuickLabeledField(
          icon: Icons.edit_outlined,
          label: '任务标题',
          child: TextField(
            controller: _title,
            maxLength: 120,
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(
              counterText: '',
            ),
          ),
        ),
        gap,
        QuickLabeledField(
          icon: Icons.palette_outlined,
          label: '任务颜色',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final item in _managedColors)
                _ColorSwatch(
                  color: item.color,
                  selected: _color.toLowerCase() == item.color.toLowerCase(),
                  canManage: canManage,
                  onTap: () => setState(() => _color = item.color),
                  onDelete: () => _deleteColor(item),
                ),
              Tooltip(
                message: '调色盘添加常用色',
                child: InkWell(
                  onTap: _pickCustomColor,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.border),
                      gradient: const SweepGradient(
                        colors: [
                          Color(0xFFFF0000),
                          Color(0xFFFFFF00),
                          Color(0xFF00FF00),
                          Color(0xFF00FFFF),
                          Color(0xFF0000FF),
                          Color(0xFFFF00FF),
                          Color(0xFFFF0000),
                        ],
                      ),
                    ),
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: palette.fieldFill,
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.border),
                      ),
                      child: Icon(Icons.add, size: 11, color: palette.ink),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!editing) ...[
          gap,
          QuickLabeledField(
            icon: Icons.layers_outlined,
            label: '排布方式',
            child: Row(
              children: [
                Expanded(
                  child: QuickSolidChoice(
                    selected: _once,
                    label: '单次 · 一天',
                    onTap: () {
                      setState(() => _once = true);
                      widget.onChanged?.call();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: QuickSolidChoice(
                    selected: !_once,
                    label: '指定日期 · 批量生成',
                    onTap: () {
                      setState(() => _once = false);
                      widget.onChanged?.call();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
        gap,
        if (_once || editing) ...[
          QuickLabeledField(
            icon: Icons.event_outlined,
            label: '日期',
            child: AppDateField(
              label: '',
              compact: true,
              value: _date,
              onChanged: (value) => setState(() => _date = value),
            ),
          ),
          gap,
          QuickLabeledField(
            icon: Icons.schedule,
            label: '开始时间',
            child: AppTimeField(
              label: '',
              compact: true,
              value: _startTime,
              onChanged: (value) => setState(() => _startTime = value),
            ),
          ),
        ] else ...[
          QuickLabeledField(
            icon: Icons.schedule,
            label: '开始时刻',
            child: AppTimeField(
              label: '',
              compact: true,
              value: _startTime,
              onChanged: (value) => setState(() => _startTime = value),
            ),
          ),
          const SizedBox(height: 8),
          ScheduleDatesPicker(
            value: _dates,
            compact: true,
            holidaysForYear: widget.holidaysForYear,
            onChanged: (value) {
              setState(() => _dates = value);
              widget.onChanged?.call();
            },
          ),
        ],
        gap,
        QuickLabeledField(
          icon: Icons.hourglass_bottom_outlined,
          label: '时长（分钟）',
          child: TextField(
            controller: _duration,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(),
          ),
        ),
        gap,
        QuickLabeledField(
          icon: Icons.payments_outlined,
          label: '任务薪资（元，可空）',
          child: TextField(
            controller: _salary,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(hintText: '留空或 0 表示没有薪资'),
          ),
        ),
        gap,
        QuickLabeledField(
          icon: Icons.notes_outlined,
          label: '备注（可选）',
          child: TextField(
            controller: _notes,
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(),
          ),
        ),
      ],
    );
  }
}

Future<void> _showManageMenu({
  required BuildContext context,
  required Offset globalPosition,
  VoidCallback? onEdit,
  VoidCallback? onDelete,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return;
  final selected = await showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    ),
    items: [
      if (onEdit != null)
        const PopupMenuItem(value: 'edit', child: Text('编辑')),
      if (onDelete != null)
        const PopupMenuItem(value: 'delete', child: Text('删除')),
    ],
  );
  if (selected == 'edit') onEdit?.call();
  if (selected == 'delete') onDelete?.call();
}

class _ManagedTypeChip extends StatelessWidget {
  const _ManagedTypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.canManage = false,
    this.onEdit,
    this.onDelete,
  });

  final String label;
  final bool selected;
  final bool canManage;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: canManage ? '单击选用，右键编辑/删除' : label,
      child: GestureDetector(
        onSecondaryTapDown: canManage
            ? (details) => _showManageMenu(
                  context: context,
                  globalPosition: details.globalPosition,
                  onEdit: onEdit,
                  onDelete: onDelete,
                )
            : null,
        child: InputChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.canManage = false,
    this.onDelete,
  });

  final String color;
  final bool selected;
  final bool canManage;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final fill = _hexColor(color);
    return Semantics(
      button: true,
      selected: selected,
      label: '任务颜色 $color',
      child: Tooltip(
        message: canManage ? '单击选用，右键删除' : '任务颜色',
        child: GestureDetector(
          onSecondaryTapDown: canManage
              ? (details) => _showManageMenu(
                    context: context,
                    globalPosition: details.globalPosition,
                    onDelete: onDelete,
                  )
              : null,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected
                      ? inkOn(fill).withValues(alpha: 0.45)
                      : Colors.black12,
                  width: selected ? 1.6 : 1,
                ),
              ),
              child: selected
                  ? Icon(Icons.check, size: 16, color: inkOn(fill))
                  : null,
            ),
          ),
        ),
      ),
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
    final theme = Theme.of(context);
    final palette = QuickPalette(theme);
    final radius = BorderRadius.circular(8);
    final compact = theme.copyWith(
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: palette.fieldFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        hintStyle: TextStyle(fontSize: 12, color: palette.muted),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: palette.border)),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: palette.border)),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: palette.accent, width: 1.4),
        ),
      ),
    );
    return Theme(
      data: compact,
      child: AlertDialog(
        title: Text(widget.existing == null ? '新增自定义任务' : '编辑自定义任务'),
        content: SizedBox(
          width: 440,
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
            style: FilledButton.styleFrom(shape: const StadiumBorder()),
            onPressed: () {
              final draft = _formKey.currentState?.validate();
              if (draft != null) Navigator.pop(context, draft);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

List<String> saveCustomTaskDraft({
  required CustomTaskService service,
  required CustomTaskDraft draft,
  CustomTask? existing,
}) {
  if (draft.typeLabel.trim().isNotEmpty) {
    try {
      service.addCommonType(draft.typeLabel);
    } catch (_) {}
  }
  if (draft.color.trim().isNotEmpty) {
    try {
      service.addCommonColor(draft.color);
    } catch (_) {}
  }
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
      salaryAmount: draft.salaryAmount,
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
    salaryAmount: draft.salaryAmount,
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
  Map<String,dynamic> toJson()=>{'typeLabel':typeLabel,'title':title,'color':color,'once':once,'date':date,'startTime':startTime,'dates':dates,'duration':duration,'salary':salary,'notes':notes};
  factory _CustomTaskQuickMemory.fromJson(Map<String,dynamic> v)=>_CustomTaskQuickMemory(
    typeLabel:v['typeLabel'] as String,title:v['title'] as String,color:v['color'] as String,once:v['once'] as bool,
    date:v['date'] as String,startTime:v['startTime'] as String,dates:List<String>.from(v['dates'] as List),duration:v['duration'] as String,salary:v['salary'] as String? ?? '',notes:v['notes'] as String);
  const _CustomTaskQuickMemory({
    required this.typeLabel,
    required this.title,
    required this.color,
    required this.once,
    required this.date,
    required this.startTime,
    required this.dates,
    required this.duration,
    this.salary = '',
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
  final String salary;
  final String notes;
}
