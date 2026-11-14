import 'package:flutter/material.dart';
import 'package:salary_rules/salary_rules.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';

typedef RuleGrade = ({String key, String label});

const _optionLabels = {'excess_only': '仅超出部分', 'all_hours': '全部课时'};

class _TierRow {
  _TierRow(Map? value, List<RuleParamField> fields, VoidCallback onEdit)
      : from = TextEditingController(text: RuleParamField.textOf(value?['from'])),
        to = TextEditingController(text: RuleParamField.textOf(value?['to'])),
        cells = {
          for (final f in fields)
            f.key: TextEditingController(text: RuleParamField.textOf(value?[f.key]))
        } {
    for (final c in [from, to, ...cells.values]) {
      c.addListener(onEdit);
    }
  }
  final TextEditingController from;
  final TextEditingController to;
  final Map<String, TextEditingController> cells;

  void dispose() {
    from.dispose();
    to.dispose();
    for (final c in cells.values) {
      c.dispose();
    }
  }
}

/// 按规则包参数声明生成的表单状态（方案第六节第三部分）：金额、课时、数字、百分比为数字输入，
/// 开关、下拉、年级列表格（年级由机构增删）、档位列表（可增删）。
class RuleParamFormController extends ChangeNotifier {
  RuleParamFormController(this.decls, Map<String, Object?> initial, List<RuleGrade> grades)
      : grades = [...grades] {
    for (final d in decls) {
      final value = initial[d.key];
      switch (d.type) {
        case 'bool':
          _bools[d.key] = value == true;
        case 'enum':
          _enums[d.key] = value is String ? value : null;
        case 'grade_columns':
          final table = value is Map ? value : const {};
          _grades[d.key] = {
            for (final g in this.grades) g.key: _gradeRow(d, table[g.key] as Map?)
          };
          _gradeSeed[d.key] = table;
        case 'tiers':
          _tiers[d.key] = [
            for (final t in (value is List ? value : const []))
              _TierRow(t as Map, d.tierFields, notifyListeners)
          ];
        default:
          _texts[d.key] = _watch(TextEditingController(text: RuleParamField.textOf(value)));
      }
    }
  }

  final List<RuleParamDecl> decls;
  final List<RuleGrade> grades;
  final Map<String, TextEditingController> _texts = {};
  final Map<String, bool> _bools = {};
  final Map<String, String?> _enums = {};
  final Map<String, Map<String, Map<String, Object>>> _grades = {};
  final Map<String, Map> _gradeSeed = {};
  final Map<String, List<_TierRow>> _tiers = {};

  TextEditingController _watch(TextEditingController c) => c..addListener(notifyListeners);

  bool get hasGradeTable => decls.any((d) => d.type == 'grade_columns');

  Map<String, Object> _gradeRow(RuleParamDecl d, Map? row) => {
        for (final c in d.columns)
          c.key: switch (c.type) {
            'bool' => row?[c.key] == true,
            'enum' => (row?[c.key] as String?) ?? '',
            _ => _watch(TextEditingController(text: RuleParamField.textOf(row?[c.key]))),
          }
      };

  /// 机构年级列表变化后同步各年级表的行（新年级按参数默认值预填）。
  void setGrades(List<RuleGrade> next) {
    grades
      ..clear()
      ..addAll(next);
    for (final d in decls.where((d) => d.type == 'grade_columns')) {
      final rows = _grades[d.key]!;
      final defaults = d.defaultValue is Map ? d.defaultValue as Map : const {};
      for (final g in next) {
        rows.putIfAbsent(g.key,
            () => _gradeRow(d, (_gradeSeed[d.key]?[g.key] ?? defaults[g.key]) as Map?));
      }
    }
    notifyListeners();
  }

  void setBool(String key, bool value) {
    _bools[key] = value;
    notifyListeners();
  }

  void setEnum(String key, String? value) {
    _enums[key] = value;
    notifyListeners();
  }

  void setGradeCell(String key, String grade, String column, Object value) {
    _grades[key]![grade]![column] = value;
    notifyListeners();
  }

  void addTier(RuleParamDecl d) {
    _tiers[d.key]!.add(_TierRow(null, d.tierFields, notifyListeners));
    notifyListeners();
  }

  void removeTier(String key, int index) {
    _tiers[key]!.removeAt(index).dispose();
    notifyListeners();
  }

  /// 表单 → 参数（数字为精确十进制）。空着的标量不提交，引擎按目录默认值计算。
  Map<String, Object?> values() {
    final out = <String, Object?>{};
    for (final d in decls) {
      switch (d.type) {
        case 'bool':
          out[d.key] = _bools[d.key] ?? false;
        case 'enum':
          final v = _enums[d.key];
          if (v != null) out[d.key] = v;
        case 'grade_columns':
          final table = <String, Object?>{};
          for (final g in grades) {
            final row = _grades[d.key]![g.key]!;
            final cells = <String, Object?>{};
            for (final c in d.columns) {
              final cell = row[c.key];
              final value = cell is TextEditingController
                  ? RuleParamField(
                          key: c.key, label: '${g.label}的${c.label}', type: c.type)
                      .fromText(cell.text)
                  : (cell is String && cell.isEmpty ? null : cell);
              if (value != null) cells[c.key] = value;
            }
            table[g.key] = cells;
          }
          out[d.key] = table;
        case 'tiers':
          out[d.key] = [
            for (final (i, t) in _tiers[d.key]!.indexed)
              {
                'from': RuleParamField(
                            key: 'from', label: '${d.label}第 ${i + 1} 档起点', type: 'number')
                        .fromText(t.from.text) ??
                    (throw FormatException('${d.label}第 ${i + 1} 档缺少起点')),
                if (t.to.text.trim().isNotEmpty)
                  'to': RuleParamField(
                          key: 'to', label: '${d.label}第 ${i + 1} 档终点', type: 'number')
                      .fromText(t.to.text),
                for (final f in d.tierFields)
                  if (t.cells[f.key]!.text.trim().isNotEmpty)
                    f.key: RuleParamField(
                            key: f.key, label: '${d.label}第 ${i + 1} 档${f.label}', type: f.type)
                        .fromText(t.cells[f.key]!.text),
              }
          ];
        default:
          final value = d.field.fromText(_texts[d.key]!.text);
          if (value != null) out[d.key] = value;
      }
    }
    return out;
  }

  @override
  void dispose() {
    for (final c in _texts.values) {
      c.dispose();
    }
    for (final table in _grades.values) {
      for (final row in table.values) {
        for (final cell in row.values) {
          if (cell is TextEditingController) cell.dispose();
        }
      }
    }
    for (final rows in _tiers.values) {
      for (final r in rows) {
        r.dispose();
      }
    }
    super.dispose();
  }
}

String _rangeHint(RuleParamField f) {
  final parts = <String>[
    if (f.min != null) '不小于 ${f.min!.toCanonicalString()}',
    if (f.max != null) '不大于 ${f.max!.toCanonicalString()}',
  ];
  return parts.join('，');
}

class RuleParamForm extends StatelessWidget {
  const RuleParamForm({super.key, required this.controller, this.enabled = true});

  final RuleParamFormController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in controller.decls) ...[
            _decl(context, d),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _numberField(TextEditingController c, RuleParamField f, {String? label}) => TextField(
        key: ValueKey('rule-param-${label ?? f.key}'),
        controller: c,
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label ?? f.label,
          suffixText: f.unit.isEmpty ? null : f.unit,
          helperText: _rangeHint(f).isEmpty ? null : _rangeHint(f),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );

  Widget _decl(BuildContext context, RuleParamDecl d) {
    final theme = Theme.of(context);
    switch (d.type) {
      case 'bool':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(d.label),
          subtitle: d.field.description.isEmpty ? null : Text(d.field.description),
          value: controller._bools[d.key] ?? false,
          onChanged: enabled ? (v) => controller.setBool(d.key, v) : null,
        );
      case 'enum':
        return DropdownButtonFormField<String>(
          initialValue: controller._enums[d.key],
          decoration: InputDecoration(
              labelText: d.label, border: const OutlineInputBorder(), isDense: true),
          items: [
            for (final o in d.field.options)
              DropdownMenuItem(value: o, child: Text(_optionLabels[o] ?? o)),
          ],
          onChanged: enabled ? (v) => controller.setEnum(d.key, v) : null,
        );
      case 'grade_columns':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(d.label, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            if (controller.grades.isEmpty)
              const Text('机构还没有年级，请先在上方年级列表中添加。'),
            for (final g in controller.grades)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                        width: 72,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(g.label, overflow: TextOverflow.ellipsis),
                        )),
                    for (final c in d.columns) ...[
                      const SizedBox(width: 6),
                      Expanded(child: _gradeCell(d, g, c)),
                    ],
                  ],
                ),
              ),
          ],
        );
      case 'tiers':
        final rows = controller._tiers[d.key]!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text(d.label, style: theme.textTheme.titleSmall)),
              TextButton.icon(
                onPressed: enabled ? () => controller.addTier(d) : null,
                icon: const Icon(Icons.add),
                label: const Text('加一档'),
              ),
            ]),
            if (rows.isEmpty) const Text('没有档位（不计这项）'),
            for (final (i, t) in rows.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Expanded(
                      child: _numberField(t.from,
                          const RuleParamField(key: 'from', label: '起点', type: 'number'),
                          label: '第 ${i + 1} 档起点')),
                  const SizedBox(width: 6),
                  Expanded(
                      child: _numberField(t.to,
                          const RuleParamField(key: 'to', label: '终点', type: 'number'),
                          label: '终点（空=不封顶）')),
                  for (final f in d.tierFields) ...[
                    const SizedBox(width: 6),
                    Expanded(child: _numberField(t.cells[f.key]!, f)),
                  ],
                  IconButton(
                    tooltip: '删除这一档',
                    onPressed: enabled ? () => controller.removeTier(d.key, i) : null,
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
          ],
        );
      default:
        return _numberField(controller._texts[d.key]!, d.field);
    }
  }

  Widget _gradeCell(RuleParamDecl d, RuleGrade g, RuleParamField c) {
    final cell = controller._grades[d.key]![g.key]![c.key]!;
    if (cell is TextEditingController) {
      return _numberField(cell, c, label: c.label);
    }
    if (c.type == 'bool') {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(c.label),
        value: cell == true,
        onChanged: enabled
            ? (v) => controller.setGradeCell(d.key, g.key, c.key, v ?? false)
            : null,
      );
    }
    return DropdownButtonFormField<String>(
      initialValue: (cell as String).isEmpty ? null : cell,
      decoration: InputDecoration(
          labelText: c.label, border: const OutlineInputBorder(), isDense: true),
      items: [
        for (final o in c.options) DropdownMenuItem(value: o, child: Text(_optionLabels[o] ?? o)),
      ],
      onChanged:
          enabled ? (v) => controller.setGradeCell(d.key, g.key, c.key, v ?? '') : null,
    );
  }
}

/// 机构年级列表编辑（年级是框架数据，规则包只声明每个年级要填的列）。
class RuleGradeListEditor extends StatefulWidget {
  const RuleGradeListEditor(
      {super.key, required this.grades, required this.onChanged, this.enabled = true});

  final List<RuleGrade> grades;
  final ValueChanged<List<RuleGrade>> onChanged;
  final bool enabled;

  @override
  State<RuleGradeListEditor> createState() => _RuleGradeListEditorState();
}

class _RuleGradeListEditorState extends State<RuleGradeListEditor> {
  Future<void> _add() async {
    final used = {for (final g in widget.grades) g.key};
    final standard = [
      for (final e in gradeLevelLabels.entries)
        if (!used.contains(e.key)) (key: e.key, label: e.value)
    ];
    final label = TextEditingController();
    final picked = await showDialog<RuleGrade>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加年级'),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final g in standard)
              ListTile(
                  dense: true,
                  title: Text(g.label),
                  onTap: () => Navigator.pop(context, g)),
            TextField(
              controller: label,
              decoration: const InputDecoration(
                  labelText: '其他年级名称（例如 初一）', border: OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final text = label.text.trim();
              if (text.isEmpty) return;
              var n = 1;
              while (used.contains('custom_$n')) {
                n++;
              }
              Navigator.pop(context, (key: 'custom_$n', label: text));
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
    label.dispose();
    if (picked != null) widget.onChanged([...widget.grades, picked]);
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final g in widget.grades)
          InputChip(
            label: Text(g.label),
            onDeleted: widget.enabled && widget.grades.length > 1
                ? () => widget.onChanged([
                      for (final x in widget.grades)
                        if (x.key != g.key) x
                    ])
                : null,
          ),
        TextButton.icon(
          onPressed: widget.enabled ? _add : null,
          icon: const Icon(Icons.add),
          label: const Text('添加年级'),
        ),
      ],
    );
  }
}

String formatFen(int? fen) => fen == null ? '—' : '¥${(fen / 100).toStringAsFixed(2)}';

/// 参数快照中的数值文本，供说明与差异展示。
String ruleValueText(Object? value) => switch (value) {
      null => '未填写',
      Rational r => r.toCanonicalString(),
      bool b => b ? '是' : '否',
      _ => '$value',
    };
