import 'errors.dart';
import 'hashing.dart';
import 'package.dart';

/// 规则包版本号「主.次.修」。
class PackageVersion implements Comparable<PackageVersion> {
  const PackageVersion(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static PackageVersion parse(String text, {String path = '/version'}) {
    if (!packageVersionPattern.hasMatch(text)) {
      throw RuleError(
          'E_SCHEMA', '版本号「$text」必须是「主.次.修」三段式，每段为不带前导零的整数（例如 1.0.0）',
          path: path);
    }
    final parts = text.split('.').map(int.parse).toList();
    return PackageVersion(parts[0], parts[1], parts[2]);
  }

  @override
  int compareTo(PackageVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  /// 从本版本到 [next] 升了哪一段：major、minor、patch；相同为 none，降低为 downgrade。
  String bumpTo(PackageVersion next) {
    final order = next.compareTo(this);
    if (order == 0) return 'none';
    if (order < 0) return 'downgrade';
    if (next.major != major) return 'major';
    if (next.minor != minor) return 'minor';
    return 'patch';
  }

  @override
  String toString() => '$major.$minor.$patch';
}

int compareVersions(String a, String b) =>
    PackageVersion.parse(a).compareTo(PackageVersion.parse(b));

const Set<String> _textOnlyTopLevelKeys = {
  'id', 'name', 'version', 'description', 'source', 'tests', 'fixtures', //
  'semanticParams', 'explain',
};

/// 计算形式：去掉只影响身份、文案和测试的内容后剩下的规则结构。
///
/// 去掉的内容：顶层 `id`、`name`、`version`、`description`、`source`、`tests`、
/// `fixtures`、`semanticParams`、`explain`；参数、列、档位字段、自定义字段的 `label`、`description`；明细的显示名
/// `line` 与文字形式的 `reason`；延迟权益的 `description`。其余（表达式、参数类型与
/// 默认值、上下限、期间定义、结算方式、lineId 等）都视为金额算法的一部分。
Map<String, Object?> computationForm(Map<String, Object?> root) {
  Map<String, Object?> without(Object? raw, Set<String> keys) => {
        for (final e in (raw as Map<String, Object?>).entries)
          if (!keys.contains(e.key)) e.key: e.value,
      };

  Map<String, Object?> param(Object? raw) {
    final map = without(raw, const {'label', 'description'});
    for (final key in const ['columns', 'fields']) {
      final list = map[key];
      if (list is List<Object?>) {
        map[key] = [
          for (final c in list) without(c, const {'label'})
        ];
      }
    }
    return map;
  }

  Map<String, Object?> line(Object? raw) {
    final map = without(raw, const {'line'});
    if (map['reason'] is String) map.remove('reason');
    return map;
  }

  List<Object?> lines(Object? raw) =>
      [for (final l in raw as List<Object?>) line(l)];

  final out = <String, Object?>{};
  for (final e in root.entries) {
    if (_textOnlyTopLevelKeys.contains(e.key)) continue;
    final value = e.value;
    switch (e.key) {
      case 'parameters':
        out[e.key] = [for (final p in value as List<Object?>) param(p)];
      case 'customFields':
        out[e.key] = [
          for (final f in value as List<Object?>)
            without(f, const {'label', 'description'})
        ];
      case 'session':
        out[e.key] = {
          for (final b in (value as Map<String, Object?>).entries)
            b.key: (b.value as Map<String, Object?>).containsKey('lines')
                ? {'lines': lines((b.value as Map<String, Object?>)['lines'])}
                : line(b.value),
        };
      case 'period':
        final map = Map.of(value as Map<String, Object?>);
        map['lines'] = lines(map['lines']);
        out[e.key] = map;
      case 'monthly':
        out[e.key] = lines(value);
      case 'obligations':
        out[e.key] = [
          for (final o in value as List<Object?>)
            without(o, const {'description'})
        ];
      default:
        out[e.key] = value;
    }
  }
  return out;
}

/// 金额算法摘要：计算形式的规范化 JSON 的 SHA-256。只改文案、说明或测试时不变。
String computationDigest(RulePackage package) =>
    digestOf(computationForm(package.value));

/// 版本规则检查：同一规则包的新版本必须更高；金额算法变化必须升主版本或次版本，
/// 只改文案（或测试）才可以只升修订号。
Map<String, Object?> checkVersionChange(
    RulePackage previous, RulePackage next) {
  final errors = <RuleError>[];
  final from = PackageVersion.parse(previous.version);
  final to = PackageVersion.parse(next.version);
  final bump = from.bumpTo(to);
  final computationChanged =
      computationDigest(previous) != computationDigest(next);
  final contentChanged = previous.digest != next.digest;
  if (previous.id != next.id) {
    errors.add(RuleError('E_VERSION_ID',
        '新旧版本的规则包 id 不同（「${previous.id}」与「${next.id}」），不是同一个规则包的版本',
        path: '/id'));
  } else if (contentChanged && (bump == 'none' || bump == 'downgrade')) {
    errors.add(RuleError(
        'E_VERSION_NOT_NEWER',
        bump == 'none'
            ? '内容有变化但版本号仍是 ${next.version}；修改规则包必须提高版本号'
            : '新版本号 ${next.version} 低于已有版本 ${previous.version}；版本号只能提高',
        path: '/version'));
  } else if (bump == 'patch' && computationChanged) {
    errors.add(RuleError(
        'E_VERSION_BUMP',
        '金额算法有变化（表达式、参数类型或默认值、期间或结算方式等），但版本号只升了修订号'
            '（${previous.version} → ${next.version}）；改金额算法必须升主版本或次版本'
            '（例如 ${from.major}.${from.minor + 1}.0），只改文案才升修订号',
        path: '/version'));
  }
  return {
    'id': next.id,
    'previous': previous.version,
    'next': next.version,
    'bump': bump,
    'contentChanged': contentChanged,
    'computationChanged': computationChanged,
    'previousComputationDigest': computationDigest(previous),
    'nextComputationDigest': computationDigest(next),
    'passed': errors.isEmpty,
    'errors': [for (final e in errors) e.toJson()],
  };
}
