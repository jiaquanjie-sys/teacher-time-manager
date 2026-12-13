import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';

const _teal = Color(0xFF1F6B5A);
const _idleFill = Color(0xFFF1F5F9);
const _idleBorder = Color(0xFFD5E3DE);
const _selectedFill = Color(0xFFE6F4EF);

/// 排课卡片用实心选中态；其他表单保持原来的浅底描边。
enum LessonDurationAppearance { standard, solid }

/// 机构预设 + 自定义。
/// [compact] 为 true 时用下拉（适合周视图弹层等窄空间），否则用等宽网格。
class LessonDurationField extends StatefulWidget {
  const LessonDurationField({
    super.key,
    required this.presets,
    required this.valueMinutes,
    required this.onChanged,
    this.label = '课时长度',
    this.compact = false,
    this.showLabel = true,
    this.appearance = LessonDurationAppearance.standard,
  });

  final List<int> presets;
  final int valueMinutes;
  final ValueChanged<int> onChanged;
  final String label;
  final bool compact;
  final bool showLabel;
  final LessonDurationAppearance appearance;

  @override
  State<LessonDurationField> createState() => _LessonDurationFieldState();
}

class _LessonDurationFieldState extends State<LessonDurationField> {
  late final TextEditingController _custom;
  var _customMode = false;

  List<int> get _presets => resolveLessonDurationPresets(widget.presets);

  @override
  void initState() {
    super.initState();
    _customMode = !_presets.contains(widget.valueMinutes);
    _custom = TextEditingController(
      text: widget.valueMinutes > 0 ? '${widget.valueMinutes}' : '',
    );
  }

  @override
  void didUpdateWidget(covariant LessonDurationField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 仅当外部分钟数变化时同步模式；presets 每次新建 List 不能清掉「自定义」。
    if (oldWidget.valueMinutes != widget.valueMinutes) {
      final inPreset = _presets.contains(widget.valueMinutes);
      _customMode = !inPreset;
      if (_customMode) {
        final text = widget.valueMinutes > 0 ? '${widget.valueMinutes}' : '';
        if (_custom.text != text) {
          _custom.text = text;
        }
      }
      return;
    }
    // 预设列表变了、当前值已不在其中 → 进入自定义
    if (!_presets.contains(widget.valueMinutes) && !_customMode) {
      _customMode = true;
      final text = widget.valueMinutes > 0 ? '${widget.valueMinutes}' : '';
      if (_custom.text != text) {
        _custom.text = text;
      }
    }
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _selectPreset(int minutes) {
    setState(() => _customMode = false);
    widget.onChanged(minutes);
  }

  void _enterCustom() {
    setState(() => _customMode = true);
    final current = widget.valueMinutes > 0
        ? widget.valueMinutes
        : (_presets.isNotEmpty ? _presets.first : 60);
    if (_custom.text != '$current') {
      _custom.text = '$current';
    }
    // 值未变时不要 onChanged，避免父级重建误伤自定义态
    if (current != widget.valueMinutes) {
      widget.onChanged(current);
    }
  }

  void _onCustomText(String raw) {
    final minutes = int.tryParse(raw.trim());
    if (minutes == null) return;
    if (minutes < kLessonDurationMinMinutes ||
        minutes > kLessonDurationMaxMinutes) {
      return;
    }
    widget.onChanged(minutes);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return _buildCompact();
    }
    return _buildGrid();
  }

  Widget _buildCompact() {
    const customKey = 'custom';
    final presets = _presets;
    final dropdownValue = _customMode
        ? customKey
        : (presets.contains(widget.valueMinutes)
            ? '${widget.valueMinutes}'
            : customKey);
    final labelStyle = const TextStyle(
      fontSize: 10,
      color: Color(0xFF64748B),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: labelStyle),
        DropdownButtonFormField<String>(
          value: dropdownValue,
          isDense: true,
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(),
          ),
          style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A)),
          items: [
            for (final minutes in presets)
              DropdownMenuItem(
                value: '$minutes',
                child: Text('$minutes 分钟'),
              ),
            const DropdownMenuItem(
              value: customKey,
              child: Text('自定义…'),
            ),
          ],
          onChanged: (value) {
            if (value == null) return;
            if (value == customKey) {
              _enterCustom();
              return;
            }
            final minutes = int.tryParse(value);
            if (minutes != null) {
              _selectPreset(minutes);
            }
          },
        ),
        if (_customMode) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _custom,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              labelText:
                  '分钟（$kLessonDurationMinMinutes–$kLessonDurationMaxMinutes）',
              labelStyle: const TextStyle(fontSize: 11),
              border: const OutlineInputBorder(),
            ),
            onChanged: _onCustomText,
          ),
        ],
      ],
    );
  }

  Widget _buildGrid() {
    final presets = _presets;
    final solid = widget.appearance == LessonDurationAppearance.solid;
    final cells = <({String label, bool selected, bool custom, VoidCallback onTap})>[
      for (final minutes in presets)
        (
          label: '$minutes',
          selected: !_customMode && widget.valueMinutes == minutes,
          custom: false,
          onTap: () => _selectPreset(minutes),
        ),
      (
        label: '自定义',
        selected: _customMode,
        custom: true,
        onTap: _enterCustom,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showLabel && widget.label.isNotEmpty) ...[
          Text(
            widget.label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 4),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = solid ? 8.0 : 4.0;
            final columns = solid
                ? (constraints.maxWidth >= 300
                    ? 4
                    : (constraints.maxWidth >= 180 ? 3 : 2))
                : (constraints.maxWidth >= 320
                    ? 4
                    : (constraints.maxWidth >= 220 ? 3 : 2));
            final cellW =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final cell in cells)
                  SizedBox(
                    width: cellW,
                    child: _DurationCell(
                      label: cell.label,
                      selected: cell.selected,
                      onTap: cell.onTap,
                      solid: solid,
                      custom: cell.custom,
                    ),
                  ),
              ],
            );
          },
        ),
        if (_customMode) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _custom,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText:
                  '分钟（$kLessonDurationMinMinutes–$kLessonDurationMaxMinutes）',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: _onCustomText,
          ),
        ],
      ],
    );
  }
}

class _DurationCell extends StatelessWidget {
  const _DurationCell({
    required this.label,
    required this.selected,
    required this.onTap,
    this.solid = false,
    this.custom = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool solid;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    if (!solid) {
      return _standard(context);
    }
    final scheme = Theme.of(context).colorScheme;
    final fill = selected
        ? scheme.primary
        : Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.04), scheme.surface);
    final border = selected ? scheme.primary : scheme.outlineVariant;
    final fg = selected ? scheme.onPrimary : scheme.onSurface;
    final radius = BorderRadius.circular(8);
    final meaning = custom ? '$label，自定义分钟' : '$label 分钟';
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '$meaning，已选中' : meaning,
      child: Material(
        color: fill,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: border, width: selected ? 1.4 : 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (custom && !selected) ...[
                  Icon(Icons.edit_outlined, size: 13, color: fg),
                  const SizedBox(width: 2),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                      height: 1.0,
                    ),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 2),
                  Icon(Icons.check, size: 14, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _standard(BuildContext context) {
    return Material(
      color: selected ? _selectedFill : _idleFill,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected ? _teal : _idleBorder,
              width: selected ? 1.2 : 1,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? _teal : const Color(0xFF475569),
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

/// 机构编辑：勾选/增减常用课时预设。
class InstitutionDurationPresetsEditor extends StatefulWidget {
  const InstitutionDurationPresetsEditor({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final List<int> value;
  final ValueChanged<List<int>> onChanged;

  @override
  State<InstitutionDurationPresetsEditor> createState() =>
      _InstitutionDurationPresetsEditorState();
}

class _InstitutionDurationPresetsEditorState
    extends State<InstitutionDurationPresetsEditor> {
  final _add = TextEditingController();

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  Set<int> get _selected => widget.value.toSet();

  void _toggle(int minutes, bool selected) {
    final next = {..._selected};
    if (selected) {
      next.add(minutes);
    } else {
      next.remove(minutes);
    }
    if (next.isEmpty) {
      widget.onChanged(List<int>.from(kDefaultLessonDurationPresets));
      return;
    }
    widget.onChanged(normalizeLessonDurationPresets(next));
  }

  void _addCustom() {
    final minutes = int.tryParse(_add.text.trim());
    if (minutes == null) return;
    if (minutes < kLessonDurationMinMinutes ||
        minutes > kLessonDurationMaxMinutes) {
      return;
    }
    final next = normalizeLessonDurationPresets([...widget.value, minutes]);
    widget.onChanged(next);
    _add.clear();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final catalog = normalizeLessonDurationPresets([
      ...kDefaultLessonDurationPresets,
      ...widget.value,
      30,
      100,
      150,
      180,
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '常用课时（分钟）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 4.0;
            final columns = constraints.maxWidth >= 320 ? 6 : 4;
            final cellW =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final minutes in catalog)
                  SizedBox(
                    width: cellW,
                    child: _DurationCell(
                      label: '$minutes',
                      selected: selected.contains(minutes),
                      onTap: () =>
                          _toggle(minutes, !selected.contains(minutes)),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _add,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '添加分钟',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _addCustom(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _addCustom,
              child: const Text('添加'),
            ),
          ],
        ),
      ],
    );
  }
}
