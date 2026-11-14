import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 规则包声明的一个自定义字段（方案第六节第四部分）。真实身份是 [id]（D34）；[label] 只用于显示。
class CustomFieldDecl {
  const CustomFieldDecl({
    required this.id,
    required this.packageId,
    required this.key,
    required this.schemaVersion,
    required this.owner,
    required this.field,
    required this.aliasIds,
    required this.declaration,
  });

  final String id;
  final String packageId;
  final String key;
  final int schemaVersion;

  /// student / lesson / institution / period。
  final String owner;

  /// 表单与取值校验用的规格（key 为字段 ID）。
  final RuleParamField field;

  /// 本包内的别名（字段改名、语义不变）。
  final List<String> aliasIds;

  /// 规则包中的原始声明（规范 JSON），写入 custom_field_definitions.declaration。
  final String declaration;

  String get label => field.label;
  String get type => field.type;
  Set<String> get keys => {key, for (final a in aliasIds) salaryFieldKeyOf(a)!};
}

const customFieldOwnerLabels = {
  'student': '学生',
  'lesson': '课次',
  'institution': '机构',
  'period': '期间',
};

List<CustomFieldDecl> customFieldDecls(String packageText) {
  final pkg = parseJson(packageText) as Map;
  final ids = {for (final d in salaryFieldDecls(packageText)) '${d.owner}.${d.key}': d};
  final out = <CustomFieldDecl>[];
  for (final raw in (pkg['customFields'] as List? ?? const [])) {
    final map = raw as Map;
    final core = ids['${map['owner']}.${map['key']}']!;
    out.add(CustomFieldDecl(
      id: core.id,
      packageId: pkg['id'] as String,
      key: core.key,
      schemaVersion: int.parse(core.id.split(':').last),
      owner: core.owner,
      field: RuleParamField.parse({...map, 'key': core.id, 'label': map['label'] ?? map['key']}),
      aliasIds: core.aliasIds,
      declaration: canonicalJson(map),
    ));
  }
  return out;
}

/// 字段值以规范 JSON 文本保存（数字为精确十进制）；空值存 SQL NULL。
String? encodeCustomFieldValue(Object? value) => value == null ? null : canonicalJson(value);

Object? decodeCustomFieldValue(Object? text) {
  if (text == null) return null;
  try {
    return parseJson(text.toString());
  } catch (_) {
    return text.toString();
  }
}

/// 按字段声明校验一个值；不合法时抛出带中文原因的 [AppException]。
Object? checkCustomFieldValue(CustomFieldDecl decl, Object? value) {
  if (value == null) return null;
  final f = decl.field;
  final what = '字段「${f.label}」';
  if (f.numeric) {
    final r = value is Rational ? value : Rational.tryParseDecimal('$value');
    if (r == null) throw AppException('$what应填写数字');
    final scale = f.scale ?? const {'money': 2, 'hours': 4, 'percent': 4, 'number': 6}[f.type]!;
    if ((r.decimalScale ?? 99) > scale) throw AppException('$what最多 $scale 位小数');
    if (f.min != null && r < f.min!) throw AppException('$what不能小于 ${f.min!.toCanonicalString()}');
    if (f.max != null && r > f.max!) throw AppException('$what不能大于 ${f.max!.toCanonicalString()}');
    return r;
  }
  switch (f.type) {
    case 'bool':
      if (value is bool) return value;
    case 'enum':
      if (value is String && f.options.contains(value)) return value;
    case 'date':
      if (value is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return value;
    default:
      if (value is String) return value;
  }
  throw AppException('$what的值「$value」不符合声明的类型');
}

/// 期间字段可填写的期间：今天所在期间与上一期间（期间字段的归属 ID 为「作用域ID|期间键」）。
List<String> rulePeriodKeys(String packageText, String today, String timezone) {
  Map? window(String date) {
    final out = localSalaryEngine({
      'op': 'periodFor',
      'package': packageText,
      'input': {'date': date, 'timezone': timezone},
    });
    return out['ok'] == true ? out['result'] as Map : null;
  }

  final current = window(today);
  if (current == null) return const [];
  final start = DateTime.parse(current['start'] as String).subtract(const Duration(days: 1));
  String two(int v) => v.toString().padLeft(2, '0');
  final previous = window('${start.year.toString().padLeft(4, '0')}-${two(start.month)}-${two(start.day)}');
  return [current['key'] as String, if (previous != null) previous['key'] as String];
}

/// 规则模式机构或计薪组当前绑定（最近修订）的规则包。
class CustomFieldScope {
  const CustomFieldScope(this.kind, this.id, this.name, this.text);
  final String kind;
  final String id;
  final String name;
  final String text;
  bool get group => kind == 'group';
}

/// 需要迁移或逐项映射的一项旧值（D34）。
class CustomFieldMigrationItem {
  const CustomFieldMigrationItem({
    required this.scope,
    required this.decl,
    required this.ownerType,
    required this.ownerId,
    required this.ownerLabel,
    required this.sources,
    required this.suggestion,
  });
  final CustomFieldScope scope;
  final CustomFieldDecl decl;
  final String ownerType;
  final String ownerId;
  final String ownerLabel;

  /// 旧字段 ID → 旧值文本。
  final Map<String, String?> sources;

  /// 旧值能按新声明原样使用时的建议值；不能时为 null，必须由用户填写或明确留空。
  final Object? suggestion;
}

/// 自定义字段的声明、取值、停用与迁移。只在服务器声明了规则框架表时写入（D55）。
class CustomFieldService {
  CustomFieldService(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Database db;
  final DateTime Function() _now;

  bool get supported => RulesInstitutionService.frameworkSupported;
  RulesFramework get _rules => RulesFramework(db, now: _now);
  String get _nowIso => _now().toUtc().toIso8601String();

  void _requireWritable() {
    if (!supported) throw const AppException(rulesUnsupportedReason);
    if (db.select('PRAGMA query_only').first.values.first == 1) {
      throw const AppException('会员已到期，资料只读：不能修改自定义字段');
    }
  }

  // ------------------------------------------------------------ 作用域与声明

  CustomFieldScope? institutionScope(String institutionId) {
    final rows = db.select(
        "SELECT name FROM salary_institutions WHERE id = ? AND calc_mode = 'rules'", [institutionId]);
    if (rows.isEmpty) return null;
    final revision = _rules.latestRevision(institutionId);
    final text = revision == null ? null : _rules.packageText(revision);
    return text == null
        ? null
        : CustomFieldScope('institution', institutionId, rows.first['name'] as String, text);
  }

  CustomFieldScope? groupScope(String groupId) {
    final rows = db.select('SELECT name FROM salary_calculation_groups WHERE id = ?', [groupId]);
    if (rows.isEmpty) return null;
    final revisions = db.select(
        'SELECT * FROM salary_group_rule_revisions WHERE group_id = ? ORDER BY created_at DESC, rowid DESC LIMIT 1',
        [groupId]);
    final text = revisions.isEmpty ? null : _rules.packageText(Map.of(revisions.first));
    return text == null ? null : CustomFieldScope('group', groupId, rows.first['name'] as String, text);
  }

  /// 机构当前所属计薪组（取 calculation_group_id；成员历史见计薪组服务）。
  String? _groupOf(String? institutionId) {
    if (institutionId == null) return null;
    final rows = db.select(
        'SELECT calculation_group_id FROM salary_institutions WHERE id = ?', [institutionId]);
    final id = rows.isEmpty ? null : rows.first['calculation_group_id'] as String?;
    return id == null || id.isEmpty ? null : id;
  }

  /// 某机构（及其计薪组）规则对 [owner] 声明的字段；机构不是规则模式时为空。
  List<({CustomFieldScope scope, CustomFieldDecl decl})> declsFor(String? institutionId, String owner) {
    final scopes = [
      if (institutionId != null) institutionScope(institutionId),
      if (_groupOf(institutionId) != null) groupScope(_groupOf(institutionId)!),
    ].nonNulls;
    return [
      for (final s in scopes)
        for (final d in customFieldDecls(s.text))
          if (d.owner == owner) (scope: s, decl: d),
    ];
  }

  List<({CustomFieldScope scope, CustomFieldDecl decl})> scopeDecls(CustomFieldScope scope, String owner) => [
        for (final d in customFieldDecls(scope.text))
          if (d.owner == owner) (scope: scope, decl: d),
      ];

  String? studentInstitution(String studentId) {
    final rows = db.select('SELECT institution_id FROM tutoring_classes WHERE id = ?', [studentId]);
    return rows.isEmpty ? null : rows.first['institution_id'] as String?;
  }

  String? lessonInstitution(String sessionId) {
    final rows = db.select(
        'SELECT COALESCE(NULLIF(s.institution_id, \'\'), c.institution_id) AS i FROM tutoring_sessions s '
        'LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.id = ?',
        [sessionId]);
    return rows.isEmpty ? null : rows.first['i'] as String?;
  }

  // ------------------------------------------------------------ 取值与保存

  Map<String, String?> _rows(String ownerType, String ownerId) => {
        for (final r in db.select(
            'SELECT definition_id, value FROM custom_field_values WHERE owner_type = ? AND owner_id = ?',
            [ownerType, ownerId]))
          r['definition_id'] as String: r['value'] as String?,
      };

  /// 字段当前值：字段 ID 没有值时按本包别名取值（与计算核心相同），不按同名字段复用其他命名空间的值。
  Map<String, Object?> values(String ownerType, String ownerId, Iterable<CustomFieldDecl> decls) {
    final rows = _rows(ownerType, ownerId);
    return {
      for (final d in decls)
        d.id: decodeCustomFieldValue(rows.containsKey(d.id)
            ? rows[d.id]
            : [for (final a in d.aliasIds) if (rows.containsKey(a)) rows[a]].firstOrNull),
    };
  }

  /// 保存字段值（先按声明校验）；同时登记字段定义。
  void save(String ownerType, String ownerId, Map<CustomFieldDecl, Object?> values) {
    if (values.isEmpty) return;
    _requireWritable();
    final checked = {for (final e in values.entries) e.key: checkCustomFieldValue(e.key, e.value)};
    _transaction(() {
      ensureDefinitions(checked.keys);
      for (final e in checked.entries) {
        _write(e.key.id, ownerType, ownerId, e.value);
      }
    });
  }

  void _write(String definitionId, String ownerType, String ownerId, Object? value) {
    db.execute(
        'INSERT INTO custom_field_values (definition_id, owner_type, owner_id, value, updated_at) VALUES (?,?,?,?,?) '
        'ON CONFLICT(definition_id, owner_type, owner_id) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at',
        [definitionId, ownerType, ownerId, encodeCustomFieldValue(value), _nowIso]);
  }

  // ------------------------------------------------------------ 定义：登记与停用

  void ensureDefinitions(Iterable<CustomFieldDecl> decls) {
    final now = _nowIso;
    for (final d in decls) {
      db.execute(
          'INSERT INTO custom_field_definitions (id, package_id, field_key, schema_version, owner_type, value_type, '
          "label, declaration, status, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,'active',?,?) "
          'ON CONFLICT(id) DO NOTHING',
          [d.id, d.packageId, d.key, d.schemaVersion, d.owner, d.type, d.label, d.declaration, now, now]);
      db.execute(
          "UPDATE custom_field_definitions SET status = 'active', label = ?, declaration = ?, updated_at = ? "
          "WHERE id = ? AND (status <> 'active' OR label <> ? OR declaration <> ?)",
          [d.label, d.declaration, now, d.id, d.label, d.declaration]);
    }
  }

  /// 按各规则模式机构与计薪组当前绑定的规则包登记字段定义；不再被任何绑定声明的字段只停用，
  /// 已有值保留供快照、回退和审计读取（第六节第四部分）。服务器不支持规则框架时不写。
  void syncDefinitions() {
    if (!supported || db.select('PRAGMA query_only').first.values.first == 1) return;
    final declared = <String, CustomFieldDecl>{};
    final scopes = [
      for (final r in db.select("SELECT id FROM salary_institutions WHERE calc_mode = 'rules'"))
        institutionScope(r['id'] as String),
      for (final r in db.select('SELECT id FROM salary_calculation_groups')) groupScope(r['id'] as String),
    ].nonNulls;
    for (final s in scopes) {
      for (final d in customFieldDecls(s.text)) {
        declared[d.id] = d;
      }
    }
    _transaction(() {
      ensureDefinitions(declared.values);
      final active = db.select("SELECT id FROM custom_field_definitions WHERE status = 'active'");
      for (final r in active) {
        if (declared.containsKey(r['id'])) continue;
        db.execute("UPDATE custom_field_definitions SET status = 'retired', updated_at = ? WHERE id = ?",
            [_nowIso, r['id']]);
      }
    });
  }

  // ------------------------------------------------------------ 迁移与逐项映射

  List<({String type, String id, String label})> _owners(CustomFieldScope scope) {
    final institutions = scope.group
        ? [
            for (final r in db.select(
                'SELECT id FROM salary_institutions WHERE calculation_group_id = ?', [scope.id]))
              r['id'] as String
          ]
        : [scope.id];
    final marks = List.filled(institutions.length, '?').join(',');
    if (institutions.isEmpty) {
      return [
        for (final r in db.select(
            "SELECT DISTINCT owner_id FROM custom_field_values WHERE owner_type = 'period' AND owner_id LIKE ?",
            ['${scope.id}|%']))
          (type: 'period', id: r['owner_id'] as String, label: '期间 ${(r['owner_id'] as String).split('|').last}'),
      ];
    }
    return [
      for (final r in db.select(
          'SELECT id, name FROM tutoring_classes WHERE institution_id IN ($marks) ORDER BY name', institutions))
        (type: 'student', id: r['id'] as String, label: '学生 ${r['name']}'),
      for (final r in db.select(
          'SELECT s.id, s.scheduled_at, c.name FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id '
          "WHERE COALESCE(NULLIF(s.institution_id, ''), c.institution_id) IN ($marks) AND s.status <> 'cancelled' "
          'AND EXISTS (SELECT 1 FROM custom_field_values v WHERE v.owner_type = \'lesson\' AND v.owner_id = s.id) '
          'ORDER BY s.scheduled_at',
          institutions))
        (
          type: 'lesson',
          id: r['id'] as String,
          label: '课次 ${(r['scheduled_at'] as String).substring(0, 10)} ${r['name'] ?? ''}'
        ),
      if (!scope.group)
        for (final id in institutions) (type: 'institution', id: id, label: '机构 ${scope.name}'),
      for (final r in db.select(
          "SELECT DISTINCT owner_id FROM custom_field_values WHERE owner_type = 'period' AND owner_id LIKE ?",
          ['${scope.id}|%']))
        (type: 'period', id: r['owner_id'] as String, label: '期间 ${(r['owner_id'] as String).split('|').last}'),
    ];
  }

  /// 机构或计薪组当前规则包声明的字段中，有同名字段旧值（旧 schemaVersion、改了类型，或来自其他规则包）
  /// 而新字段既没有值也没有别名值的各项。计算核心对这些记录停止计算，直到逐项映射（含明确留空）。
  List<CustomFieldMigrationItem> pendingMigrations(CustomFieldScope scope) {
    final decls = customFieldDecls(scope.text);
    final out = <CustomFieldMigrationItem>[];
    for (final owner in _owners(scope)) {
      final rows = _rows(owner.type, owner.id);
      if (rows.isEmpty) continue;
      for (final d in decls) {
        if (d.owner != owner.type || rows.containsKey(d.id) || d.aliasIds.any(rows.containsKey)) continue;
        final keys = d.keys;
        final sources = {
          for (final e in rows.entries)
            if (e.key != d.id && keys.contains(salaryFieldKeyOf(e.key))) e.key: e.value,
        };
        if (sources.isEmpty) continue;
        Object? suggestion;
        for (final text in sources.values) {
          try {
            suggestion = checkCustomFieldValue(d, _coerce(d, decodeCustomFieldValue(text)));
            if (suggestion != null) break;
          } on AppException {
            suggestion = null;
          }
        }
        out.add(CustomFieldMigrationItem(
            scope: scope,
            decl: d,
            ownerType: owner.type,
            ownerId: owner.id,
            ownerLabel: owner.label,
            sources: sources,
            suggestion: suggestion));
      }
    }
    return out;
  }

  /// 旧值按新类型的直观转换（只作建议，必须由用户确认）：数字文本转数字、「是/否」转开关。
  static Object? _coerce(CustomFieldDecl d, Object? old) {
    if (old == null) return null;
    if (d.field.numeric && old is String) return Rational.tryParseDecimal(old.trim()) ?? old;
    if (d.type == 'bool' && old is String) {
      return const {'是': true, 'true': true, '否': false, 'false': false}[old.trim()] ?? old;
    }
    if (d.type == 'text' && old is! String) return old is Rational ? old.toCanonicalString() : '$old';
    return old;
  }

  /// 写入用户逐项确认的映射结果；值为 null 表示明确留空（同样解除停止计算）。旧值保留不删。
  void applyMappings(List<({CustomFieldMigrationItem item, Object? value})> mappings) {
    if (mappings.isEmpty) return;
    _requireWritable();
    final checked = [
      for (final m in mappings) (item: m.item, value: checkCustomFieldValue(m.item.decl, m.value))
    ];
    _transaction(() {
      ensureDefinitions({for (final m in checked) m.item.decl.id: m.item.decl}.values);
      for (final m in checked) {
        _write(m.item.decl.id, m.item.ownerType, m.item.ownerId, m.value);
      }
    });
  }

  void _transaction(void Function() body) {
    db.execute('SAVEPOINT custom_fields');
    try {
      body();
      db.execute('RELEASE custom_fields');
    } catch (_) {
      db.execute('ROLLBACK TO custom_fields');
      db.execute('RELEASE custom_fields');
      rethrow;
    }
  }
}
