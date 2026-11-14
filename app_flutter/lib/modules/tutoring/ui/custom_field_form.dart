import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';

String _message(Object error) => userErrorMessage(error);

/// 规则包声明的自定义字段表单状态（方案第六节第四部分）：数字、文本、日期为输入框，开关、下拉。
class CustomFieldFormController extends ChangeNotifier {
  CustomFieldFormController(this.decls, Map<String, Object?> initial) {
    for (final d in decls) {
      final v = initial[d.id];
      switch (d.type) {
        case 'bool':
          _bools[d.id] = v is bool ? v : null;
        case 'enum':
          _enums[d.id] = v is String && d.field.options.contains(v) ? v : null;
        default:
          _texts[d.id] = TextEditingController(text: RuleParamField.textOf(v))..addListener(notifyListeners);
      }
    }
  }

  final List<CustomFieldDecl> decls;
  final Map<String, TextEditingController> _texts = {};
  final Map<String, bool?> _bools = {};
  final Map<String, String?> _enums = {};

  bool get isEmpty => decls.isEmpty;

  void setBool(String id, bool? v) {
    _bools[id] = v;
    notifyListeners();
  }

  void setEnum(String id, String? v) {
    _enums[id] = v;
    notifyListeners();
  }

  /// 表单 → 字段值（数字为精确十进制）；空着的字段为 null。格式错误抛 [FormatException]。
  Map<CustomFieldDecl, Object?> values() => {
        for (final d in decls)
          d: switch (d.type) {
            'bool' => _bools[d.id],
            'enum' => _enums[d.id],
            _ => d.field.fromText(_texts[d.id]!.text),
          },
      };

  @override
  void dispose() {
    for (final c in _texts.values) {
      c.dispose();
    }
    super.dispose();
  }
}

class CustomFieldForm extends StatelessWidget {
  const CustomFieldForm({super.key, required this.controller, this.enabled = true, this.title});

  final CustomFieldFormController controller;
  final bool enabled;
  final String? title;

  @override
  Widget build(BuildContext context) {
    if (controller.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title!, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
          ],
          for (final d in controller.decls) ...[
            _field(d),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _field(CustomFieldDecl d) {
    final helper = [
      if (d.field.description.isNotEmpty) d.field.description,
      if (d.field.min != null) '不小于 ${d.field.min!.toCanonicalString()}',
      if (d.field.max != null) '不大于 ${d.field.max!.toCanonicalString()}',
    ].join('，');
    switch (d.type) {
      case 'bool':
        return DropdownButtonFormField<bool?>(
          key: ValueKey('custom-field-${d.id}'),
          initialValue: controller._bools[d.id],
          decoration: InputDecoration(labelText: d.label, border: const OutlineInputBorder(), isDense: true),
          items: const [
            DropdownMenuItem(value: null, child: Text('未填写')),
            DropdownMenuItem(value: true, child: Text('是')),
            DropdownMenuItem(value: false, child: Text('否')),
          ],
          onChanged: enabled ? (v) => controller.setBool(d.id, v) : null,
        );
      case 'enum':
        return DropdownButtonFormField<String?>(
          key: ValueKey('custom-field-${d.id}'),
          initialValue: controller._enums[d.id],
          decoration: InputDecoration(labelText: d.label, border: const OutlineInputBorder(), isDense: true),
          items: [
            const DropdownMenuItem(value: null, child: Text('未填写')),
            for (final o in d.field.options) DropdownMenuItem(value: o, child: Text(o)),
          ],
          onChanged: enabled ? (v) => controller.setEnum(d.id, v) : null,
        );
      default:
        return TextField(
          key: ValueKey('custom-field-${d.id}'),
          controller: controller._texts[d.id],
          enabled: enabled,
          keyboardType: d.field.numeric ? const TextInputType.numberWithOptions(decimal: true) : null,
          decoration: InputDecoration(
            labelText: d.label,
            hintText: d.type == 'date' ? 'YYYY-MM-DD' : null,
            suffixText: d.field.unit.isEmpty ? null : d.field.unit,
            helperText: helper.isEmpty ? null : helper,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        );
    }
  }
}

/// 某个归属（学生、课次、机构、期间）的规则字段编辑器：读取声明与当前值，保存时校验并写入。
class CustomFieldOwnerEditor {
  CustomFieldOwnerEditor(this.db, this.ownerType, this.decls, String? ownerId)
      : controller = CustomFieldFormController(
            [for (final d in decls) d.decl],
            ownerId == null
                ? const {}
                : CustomFieldService(db).values(ownerType, ownerId, [for (final d in decls) d.decl]));

  /// 按机构（及其计薪组）当前规则生成；机构不是规则模式或规则没有声明该归属的字段时返回 null。
  static CustomFieldOwnerEditor? forInstitution(
      Database db, String? institutionId, String ownerType, String? ownerId) {
    final service = CustomFieldService(db);
    if (!service.supported || institutionId == null) return null;
    final decls = service.declsFor(institutionId, ownerType);
    return decls.isEmpty ? null : CustomFieldOwnerEditor(db, ownerType, decls, ownerId);
  }

  final Database db;
  final String ownerType;
  final List<({CustomFieldScope scope, CustomFieldDecl decl})> decls;
  final CustomFieldFormController controller;

  void save(String ownerId) => CustomFieldService(db).save(ownerType, ownerId, controller.values());

  void dispose() => controller.dispose();
}

/// 单独编辑一个归属的规则字段（课次、期间等没有现成表单的地方）。返回是否已保存。
Future<bool> showCustomFieldsDialog(
  BuildContext context,
  Database db, {
  required String ownerType,
  required String ownerId,
  required String title,
  String? institutionId,
  CustomFieldScope? scope,
}) async {
  final service = CustomFieldService(db);
  if (!service.supported) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: const Text(rulesUnsupportedReason),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
      ),
    );
    return false;
  }
  final decls = scope != null ? service.scopeDecls(scope, ownerType) : service.declsFor(institutionId, ownerType);
  final editor = CustomFieldOwnerEditor(db, ownerType, decls, ownerId);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => _CustomFieldsDialog(title: title, editor: editor, ownerId: ownerId),
  );
  editor.dispose();
  return ok == true;
}

class _CustomFieldsDialog extends StatefulWidget {
  const _CustomFieldsDialog({required this.title, required this.editor, required this.ownerId});
  final String title;
  final CustomFieldOwnerEditor editor;
  final String ownerId;
  @override
  State<_CustomFieldsDialog> createState() => _CustomFieldsDialogState();
}

class _CustomFieldsDialogState extends State<_CustomFieldsDialog> {
  String? _error;

  void _save() {
    try {
      widget.editor.save(widget.ownerId);
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final empty = widget.editor.controller.isEmpty;
    final sources = {for (final d in widget.editor.decls) d.scope.name}.join('、');
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (empty)
                const Text('当前规则没有声明需要在这里填写的字段。')
              else ...[
                Text('以下字段由「$sources」的规则包声明，只用于这些规则的计算。',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                CustomFieldForm(controller: widget.editor.controller),
              ],
              if (_error != null)
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        if (!empty) FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

/// 字段迁移：列出改了类型 / schemaVersion 或跨规则包切换后需要逐项映射的旧值（D34）。
/// 映射（含明确留空）后恢复计算；旧值保留不删。返回已写入的项数。
Future<int> showCustomFieldMigrationDialog(BuildContext context, Database db, CustomFieldScope scope) async {
  final items = CustomFieldService(db).pendingMigrations(scope);
  if (items.isEmpty) return 0;
  final written = await showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _MigrationDialog(db: db, scope: scope, items: items),
  );
  return written ?? 0;
}

class _MigrationDialog extends StatefulWidget {
  const _MigrationDialog({required this.db, required this.scope, required this.items});
  final Database db;
  final CustomFieldScope scope;
  final List<CustomFieldMigrationItem> items;
  @override
  State<_MigrationDialog> createState() => _MigrationDialogState();
}

class _MigrationDialogState extends State<_MigrationDialog> {
  late final List<CustomFieldFormController> _forms = [
    for (final item in widget.items) CustomFieldFormController([item.decl], {item.decl.id: item.suggestion})
  ];
  late final List<bool> _confirmed = List.filled(widget.items.length, false);
  String? _error;

  @override
  void dispose() {
    for (final f in _forms) {
      f.dispose();
    }
    super.dispose();
  }

  void _useSuggestions() => setState(() {
        for (var i = 0; i < widget.items.length; i++) {
          if (widget.items[i].suggestion != null) _confirmed[i] = true;
        }
      });

  void _apply() {
    try {
      final mappings = [
        for (var i = 0; i < widget.items.length; i++)
          if (_confirmed[i]) (item: widget.items[i], value: _forms[i].values().values.single),
      ];
      CustomFieldService(widget.db).applyMappings(mappings);
      Navigator.pop(context, mappings.length);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  String _old(CustomFieldMigrationItem item) => [
        for (final e in item.sources.entries)
          '${e.key}：${e.value == null ? '空' : RuleParamField.textOf(decodeCustomFieldValue(e.value))}'
      ].join('；');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('${widget.scope.name} · 自定义字段迁移'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  '当前规则的字段与已有旧值同名，但字段 ID 不同（改了类型或版本，或来自另一个规则包）。'
                  '软件不按同名字段自动沿用：请逐项确认新值，或明确留空。确认前这些记录暂停计算，旧值保留不删。',
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text('当前规则包未提供迁移表达式（规则语言暂不支持），只能逐项映射。', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              for (var i = 0; i < widget.items.length; i++)
                Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _confirmed[i],
                          onChanged: (v) => setState(() => _confirmed[i] = v ?? false),
                          title: Text('${widget.items[i].ownerLabel} · ${widget.items[i].decl.label}'
                              '（${customFieldOwnerLabels[widget.items[i].ownerType]}字段 ${widget.items[i].decl.id}）'),
                          subtitle: Text('旧值 ${_old(widget.items[i])}'
                              '${widget.items[i].suggestion == null ? '；不能按新类型直接使用，请填写或留空' : ''}'),
                        ),
                        CustomFieldForm(controller: _forms[i], enabled: _confirmed[i]),
                      ],
                    ),
                  ),
                ),
              if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, 0), child: const Text('稍后处理（暂停计算）')),
        TextButton(
            onPressed: widget.items.any((x) => x.suggestion != null) ? _useSuggestions : null,
            child: const Text('勾选可直接沿用的项')),
        FilledButton(onPressed: _confirmed.contains(true) ? _apply : null, child: const Text('确认勾选的映射')),
      ],
    );
  }
}
