import 'errors.dart';
import 'json_access.dart';
import 'limits.dart';
import 'package.dart';
import 'rational.dart';

const String fixturePrefix = '@fixture:';

/// 展开课次列表中的 `@fixture:<名称>` 引用（规则包 `fixtures` 中定义的批量课次）。
///
/// 夹具写法：`{"repeat": N, "lesson": {...}}` 或其数组。生成的课次 id 为
/// `<名称>#0001` 起；未写 `pricingKey` 时按本地日期零点 UTC、逻辑时钟递增生成，
/// 仅用于测试样例构造确定的先后顺序。
List<Object?> expandLessons(
    Object? raw, String path, RulePackage package, EngineLimits limits) {
  if (raw == null) return const [];
  final items = raw is String ? <Object?>[raw] : asArray(raw, path, '课次列表');
  final result = <Object?>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item is String) {
      result.addAll(
          _fixture(item, pointer(path, i), package, limits, result.length));
      if (result.length > limits.maxFixtureLessons) {
        throw RuleError(
            'E_LIMIT_FIXTURE', '课次数量超过上限 ${limits.maxFixtureLessons} 条',
            path: path);
      }
    } else {
      result.add(item);
    }
  }
  return result;
}

List<Object?> _fixture(String ref, String path, RulePackage package,
    EngineLimits limits, int offset) {
  if (!ref.startsWith(fixturePrefix)) {
    throw RuleError('E_FIXTURE', '课次列表中的文本只能是 @fixture:<名称> 引用', path: path);
  }
  final name = ref.substring(fixturePrefix.length);
  final def = package.fixtures[name];
  if (def == null) {
    throw RuleError('E_FIXTURE', '规则包 fixtures 中没有「$name」', path: path);
  }
  final defPath = pointer('/fixtures', name);
  final templates = def is List<Object?> ? def : <Object?>[def];
  final result = <Object?>[];
  var n = 0;
  for (var t = 0; t < templates.length; t++) {
    final tPath = def is List ? pointer(defPath, t) : defPath;
    final template = asObject(templates[t], tPath, '夹具');
    checkKeys(template, const {'repeat', 'lesson'}, tPath, '夹具');
    final repeat = optionalInt(template, 'repeat', tPath, '夹具',
            min: 1, max: limits.maxFixtureLessons) ??
        1;
    final lesson =
        asObject(template['lesson'], pointer(tPath, 'lesson'), '夹具课次');
    for (var r = 0; r < repeat; r++) {
      n++;
      final id = '$name#${n.toString().padLeft(4, '0')}';
      final date = lesson['date'];
      result.add({
        'studentId': '$name-student',
        ...lesson,
        'id': id,
        if (!lesson.containsKey('pricingKey'))
          'pricingKey': {
            'utc': lesson['utc'] ??
                (date is String ? '${date}T00:00:00Z' : '1970-01-01T00:00:00Z'),
            'clock': Rational.fromInt(offset + n),
            'id': id,
          },
      });
      if (offset + result.length > limits.maxFixtureLessons) {
        throw RuleError('E_LIMIT_FIXTURE',
            '夹具「$name」生成的课次超过上限 ${limits.maxFixtureLessons} 条',
            path: tPath);
      }
    }
  }
  return result;
}
