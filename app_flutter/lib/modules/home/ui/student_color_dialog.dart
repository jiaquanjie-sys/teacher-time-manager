import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

class StudentColorPick {
  const StudentColorPick({
    required this.fillHex,
    required this.accentHex,
  });

  final String? fillHex;
  final String? accentHex;
}

Future<StudentColorPick?> showStudentColorDialog({
  required BuildContext context,
  required String studentName,
  String? fillHex,
  String? accentHex,
  String? previousFillHex,
  String? previousAccentHex,
  String? title,
  String restoreDefaultLabel = '还原紫罗兰',
  Color defaultFill = defaultStudentFill,
  Color defaultAccent = defaultStudentAccent,
  String? reservedFillHex,
  String? reservedHint,
  bool singleColor = false,
  bool allowRestorePrevious = true,
}) {
  return showDialog<StudentColorPick>(
    context: context,
    builder: (context) => _StudentColorDialog(
      studentName: studentName,
      title: title ?? '编辑「$studentName」颜色',
      initialFill: parseHexColor(fillHex) ?? defaultFill,
      initialAccent: parseHexColor(accentHex) ?? defaultAccent,
      defaultFill: defaultFill,
      defaultAccent: defaultAccent,
      hadCustomFill: fillHex != null && fillHex.trim().isNotEmpty,
      hadCustomAccent: accentHex != null && accentHex.trim().isNotEmpty,
      previousFill: parseHexColor(previousFillHex),
      previousAccent: parseHexColor(previousAccentHex),
      hasPrevious: (previousFillHex != null && previousFillHex.trim().isNotEmpty) ||
          (previousAccentHex != null && previousAccentHex.trim().isNotEmpty),
      previousFillHex: previousFillHex,
      previousAccentHex: previousAccentHex,
      restoreDefaultLabel: restoreDefaultLabel,
      reservedFillHex: reservedFillHex,
      reservedHint: reservedHint ?? '未记课颜色不能使用记课完成色',
      singleColor: singleColor,
      allowRestorePrevious: allowRestorePrevious,
    ),
  );
}

class _StudentColorDialog extends StatefulWidget {
  const _StudentColorDialog({
    required this.studentName,
    required this.title,
    required this.initialFill,
    required this.initialAccent,
    required this.defaultFill,
    required this.defaultAccent,
    required this.hadCustomFill,
    required this.hadCustomAccent,
    required this.previousFill,
    required this.previousAccent,
    required this.hasPrevious,
    required this.previousFillHex,
    required this.previousAccentHex,
    required this.restoreDefaultLabel,
    required this.reservedFillHex,
    required this.reservedHint,
    required this.singleColor,
    required this.allowRestorePrevious,
  });

  final String studentName;
  final String title;
  final Color initialFill;
  final Color initialAccent;
  final Color defaultFill;
  final Color defaultAccent;
  final bool hadCustomFill;
  final bool hadCustomAccent;
  final Color? previousFill;
  final Color? previousAccent;
  final bool hasPrevious;
  final String? previousFillHex;
  final String? previousAccentHex;
  final String restoreDefaultLabel;
  final String? reservedFillHex;
  final String reservedHint;
  final bool singleColor;
  final bool allowRestorePrevious;

  @override
  State<_StudentColorDialog> createState() => _StudentColorDialogState();
}

class _StudentColorDialogState extends State<_StudentColorDialog> {
  late Color _fill;
  late Color _accent;
  late bool _useDefaultFill;
  late bool _useDefaultAccent;
  var _editingAccent = false;
  late final TextEditingController _hex;
  String? _error;

  bool _isReserved(Color fill) {
    return pendingFillReserved(
      pendingFillHex: colorToHex(fill),
      completedFillHex: widget.reservedFillHex,
    );
  }

  bool get _canRestorePrevious {
    if (!widget.allowRestorePrevious || !widget.hasPrevious) return false;
    if (widget.previousFill == null && widget.previousAccent == null) return false;
    final fill = widget.singleColor
        ? deriveFillFromAccent(widget.previousAccent ?? widget.defaultAccent)
        : (widget.previousFill ?? widget.defaultFill);
    if (widget.reservedFillHex != null && _isReserved(fill)) return false;
    return true;
  }

  void _restorePrevious() {
    setState(() {
      if (widget.singleColor) {
        _accent = widget.previousAccent ?? widget.defaultAccent;
        _fill = deriveFillFromAccent(_accent);
        _useDefaultAccent =
            widget.previousAccentHex == null || widget.previousAccentHex!.trim().isEmpty;
        _useDefaultFill = _useDefaultAccent;
      } else {
        _fill = widget.previousFill ?? widget.defaultFill;
        _accent = widget.previousAccent ?? widget.defaultAccent;
        _useDefaultFill =
            widget.previousFillHex == null || widget.previousFillHex!.trim().isEmpty;
        _useDefaultAccent =
            widget.previousAccentHex == null || widget.previousAccentHex!.trim().isEmpty;
      }
      _hex.text = colorToHex(_current);
      _error = widget.reservedFillHex != null && _isReserved(_fill)
          ? widget.reservedHint
          : null;
    });
  }

  @override
  void initState() {
    super.initState();
    _fill = widget.singleColor
        ? deriveFillFromAccent(widget.initialAccent)
        : widget.initialFill;
    _accent = widget.initialAccent;
    _useDefaultFill = widget.singleColor ? !widget.hadCustomAccent : !widget.hadCustomFill;
    _useDefaultAccent = !widget.hadCustomAccent;
    _editingAccent = widget.singleColor;
    _hex = TextEditingController(text: colorToHex(_current));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  Color get _current => _editingAccent ? _accent : _fill;

  void _setCurrent(Color color, {bool fromHexField = false}) {
    setState(() {
      if (widget.singleColor || _editingAccent) {
        _accent = color;
        _fill = deriveFillFromAccent(color);
        _useDefaultAccent = false;
        _useDefaultFill = false;
      } else {
        _fill = color;
        _useDefaultFill = false;
      }
      if (!fromHexField) {
        _hex.text = colorToHex(color);
      }
      _error = widget.reservedFillHex != null && _isReserved(_fill)
          ? widget.reservedHint
          : null;
    });
  }

  void _applyPreset(StudentColorPreset preset) {
    if (widget.reservedFillHex != null &&
        pendingFillReserved(
          pendingFillHex: colorToHex(preset.fill),
          completedFillHex: widget.reservedFillHex,
        )) {
      setState(() => _error = widget.reservedHint);
      return;
    }
    setState(() {
      _accent = preset.accent;
      _fill = widget.singleColor ? deriveFillFromAccent(preset.accent) : preset.fill;
      _useDefaultFill = false;
      _useDefaultAccent = false;
      _hex.text = colorToHex(_editingAccent ? _accent : _fill);
      _error = null;
    });
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw);
    if (parsed == null) return;
    _setCurrent(parsed, fromHexField: true);
  }

  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(_current);
    return AlertDialog(
      title: Text(widget.title),
      actionsOverflowButtonSpacing: 0,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.reservedFillHex != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '已记课完成色为保留色，未记课不可使用。',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ),
              _Preview(fill: _fill, accent: _accent, name: widget.studentName),
              const SizedBox(height: 12),
              if (!widget.singleColor) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('色块底色')),
                    ButtonSegment(value: true, label: Text('左侧深色条')),
                  ],
                  selected: {_editingAccent},
                  onSelectionChanged: (value) {
                    setState(() {
                      _editingAccent = value.first;
                      _hex.text = colorToHex(_current);
                    });
                  },
                ),
                const SizedBox(height: 12),
                const Text('推荐配色（点一组同时设定底色和左侧条）'),
              ] else
                const Text('推荐配色（只改这一条任务的颜色）'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in studentColorPresets)
                    InkWell(
                      onTap: () => _applyPreset(preset),
                      child: Opacity(
                        opacity: widget.reservedFillHex != null &&
                                pendingFillReserved(
                                  pendingFillHex: colorToHex(preset.fill),
                                  completedFillHex: widget.reservedFillHex,
                                )
                            ? 0.28
                            : 1,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: preset.fill,
                            border: Border.all(color: preset.accent, width: 3),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('调色盘'),
              _SliderRow(
                label: '色相',
                value: hsv.hue,
                max: 360,
                onChanged: (value) =>
                    _setCurrent(hsv.withHue(value).toColor()),
              ),
              _SliderRow(
                label: '饱和',
                value: hsv.saturation,
                max: 1,
                onChanged: (value) =>
                    _setCurrent(hsv.withSaturation(value).toColor()),
              ),
              _SliderRow(
                label: '明度',
                value: hsv.value,
                max: 1,
                onChanged: (value) =>
                    _setCurrent(hsv.withValue(value).toColor()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _hex,
                decoration: const InputDecoration(
                  labelText: '色号（如 #7C3AED）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: _applyHex,
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          ),
        TextButton(
          onPressed: () {
            setState(() {
              _fill = widget.defaultFill;
              _accent = widget.defaultAccent;
              _useDefaultFill = true;
              _useDefaultAccent = true;
              _hex.text = colorToHex(_current);
              _error = widget.reservedFillHex != null && _isReserved(_fill)
                  ? widget.reservedHint
                  : null;
            });
          },
          child: Text(widget.restoreDefaultLabel),
        ),
        if (widget.allowRestorePrevious)
          TextButton(
            onPressed: _canRestorePrevious ? _restorePrevious : null,
            child: const Text('恢复上一次颜色'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _error != null
              ? null
              : () {
                  if (widget.reservedFillHex != null && _isReserved(_fill)) {
                    setState(() => _error = widget.reservedHint);
                    return;
                  }
                  Navigator.pop(
                    context,
                    StudentColorPick(
                      fillHex: _useDefaultFill ? null : colorToHex(_fill),
                      accentHex: _useDefaultAccent ? null : colorToHex(_accent),
                    ),
                  );
                },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.fill,
    required this.accent,
    required this.name,
  });

  final Color fill;
  final Color accent;
  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Container(width: 6, color: accent),
          const SizedBox(width: 8),
          Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 36, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Slider(
            value: value.clamp(0, max),
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
