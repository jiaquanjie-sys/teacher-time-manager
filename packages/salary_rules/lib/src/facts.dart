import 'dates.dart';
import 'errors.dart';
import 'json_access.dart';
import 'params.dart';
import 'rational.dart';

const Set<String> lessonTypes = {'regular', 'trial', 'conversion_reward'};
const Set<String> trialKinds = {'new_sign', 'expand'};

final Rational _sixty = Rational.fromInt(60);

/// 把框架输入（课次、学生、年级、试听、机构、自定义字段）转换成规则可读的扁平数据。
///
/// 时区说明：引擎不内置 IANA 时区库。课次的 `date`、`startTime` 必须是框架在记课时
/// 按课次时区换算并冻结的本地值；`utc` 与 `timezone` 只做格式校验和排序，
/// 星期由本地日期推算。
class FactBuilder {
  FactBuilder(this.fields);

  /// 键为 `owner.key`。
  final Map<String, FieldDecl> fields;

  static const Set<String> lessonKeys = {
    'id', 'type', 'noShow', 'minutes', 'hours', 'date', 'startTime',
    'timezone', //
    'utc', 'rewardHours', 'institutionId', 'groupId', 'studentId', 'gradeKey',
    'pricingKey', 'price', 'trial', 'lines', 'fields', 'student', 'grade',
  };

  Map<String, Object?> lesson(Map<String, Object?> json, String path) {
    checkKeys(json, lessonKeys, path, '课次');
    final type = requireString(json, 'type', path, '课次');
    if (!lessonTypes.contains(type)) {
      throw RuleError('E_INPUT', '课型「$type」不支持；可选：${lessonTypes.join('、')}',
          path: pointer(path, 'type'));
    }
    final noShow = optionalBool(json, 'noShow', path, '课次') ?? false;
    final minutes = _minutes(json, path);
    final rewardHours = optionalNumber(json, 'rewardHours', path, '课次');
    if (rewardHours != null && rewardHours.isNegative) {
      throw RuleError('E_INPUT', '奖励课时不能为负数',
          path: pointer(path, 'rewardHours'));
    }
    final dateText = optionalString(json, 'date', path, '课次');
    final date = dateText == null
        ? null
        : LocalDate.parse(dateText, pointer(path, 'date'), '课次本地日期');
    final startTime = optionalString(json, 'startTime', path, '课次');
    if (startTime != null && !localTimePattern.hasMatch(startTime)) {
      throw RuleError('E_DATE', '开始时间「$startTime」应为 HH:mm',
          path: pointer(path, 'startTime'));
    }
    final timezone = optionalString(json, 'timezone', path, '课次');
    if (timezone != null && !ianaZonePattern.hasMatch(timezone)) {
      throw RuleError('E_DATE', '时区「$timezone」不是有效的 IANA 时区名',
          path: pointer(path, 'timezone'));
    }
    final utc = optionalString(json, 'utc', path, '课次');
    if (utc != null) UtcInstant.parse(utc, pointer(path, 'utc'));
    return {
      'lesson.id': optionalString(json, 'id', path, '课次'),
      'lesson.type': type,
      'lesson.noShow': noShow,
      'lesson.minutes': minutes == null ? null : Rational.fromInt(minutes),
      'lesson.hours':
          minutes == null ? null : Rational.fromInt(minutes) / _sixty,
      'lesson.date': date?.toString(),
      'lesson.weekday': date == null ? null : Rational.fromInt(date.isoWeekday),
      'lesson.startTime': startTime,
      'lesson.timezone': timezone,
      'lesson.utc': utc,
      'lesson.rewardHours': rewardHours,
      'lesson.institutionId': optionalString(json, 'institutionId', path, '课次'),
      ...ownerFields('lesson', json['fields'], pointer(path, 'fields')),
    };
  }

  int? _minutes(Map<String, Object?> json, String path) {
    final minutes = optionalInt(json, 'minutes', path, '课次');
    final hours = optionalNumber(json, 'hours', path, '课次');
    if (hours == null) return minutes;
    final fromHours = hours * _sixty;
    final asInt = fromHours.toSafeInt();
    if (asInt == null || asInt < 0) {
      throw RuleError('E_INPUT', '课时 ${hours.toCanonicalString()} 不能换算成整数分钟',
          path: pointer(path, 'hours'));
    }
    if (minutes != null && minutes != asInt) {
      throw RuleError('E_INPUT', '课次同时给出的 minutes 与 hours 不一致', path: path);
    }
    return asInt;
  }

  static const Set<String> studentKeys = {
    'id', 'customHourlyRate', 'gradeKey', 'fields', 'base',
    'priorRegularHours', //
    'priorRegularHoursHere', 'priorRegularHoursGroup',
  };

  Map<String, Object?> student(Map<String, Object?>? json, String path,
      {String? id}) {
    final map = json ?? const <String, Object?>{};
    checkKeys(map, studentKeys, path, '学生');
    final rate = optionalNumber(map, 'customHourlyRate', path, '学生');
    if (rate != null && rate.isNegative) {
      throw RuleError('E_INPUT', '学生自定义时薪不能为负数',
          path: pointer(path, 'customHourlyRate'));
    }
    return {
      'student.id': optionalString(map, 'id', path, '学生') ?? id,
      'student.customHourlyRate': rate,
      ...ownerFields('student', map['fields'], pointer(path, 'fields')),
    };
  }

  Map<String, Object?> grade(String? key, String? label) =>
      {'grade.key': key, 'grade.label': label};

  Map<String, Object?> trial(Object? raw, String path) {
    if (raw == null) return const {'trial.kind': null, 'trial.converted': null};
    final map = asObject(raw, path, '试听信息');
    checkKeys(map, const {'kind', 'converted'}, path, '试听信息');
    final kind = optionalString(map, 'kind', path, '试听信息');
    if (kind != null && !trialKinds.contains(kind)) {
      throw RuleError('E_INPUT', '试听类型「$kind」不支持；可选：new_sign、expand',
          path: pointer(path, 'kind'));
    }
    return {
      'trial.kind': kind,
      'trial.converted': optionalBool(map, 'converted', path, '试听信息'),
    };
  }

  Map<String, Object?> institution(Object? raw, String path) {
    if (raw == null) return const {'institution.id': null};
    final map = asObject(raw, path, '机构');
    checkKeys(map, const {'id', 'fields'}, path, '机构');
    return {
      'institution.id': optionalString(map, 'id', path, '机构'),
      ...ownerFields('institution', map['fields'], pointer(path, 'fields')),
    };
  }

  /// 自定义字段值：键可写稳定字段 ID（`<包ID>:<key>:<版本>`）或本包内的字段 key；
  /// 其他命名空间的字段 ID 不属于本规则包，忽略。
  Map<String, Object?> ownerFields(String owner, Object? raw, String path) {
    final result = <String, Object?>{
      for (final f in fields.values)
        if (f.owner == owner) 'field.$owner.${f.key}': null,
    };
    if (raw == null) return result;
    final map = asObject(raw, path, '自定义字段');
    for (final entry in map.entries) {
      FieldDecl? decl;
      for (final f in fields.values) {
        if (f.owner == owner && (f.id == entry.key || f.key == entry.key))
          decl = f;
      }
      if (decl == null) {
        if (entry.key.contains(':')) continue;
        throw RuleError('E_UNKNOWN_FIELD', '规则包没有声明 $owner 字段「${entry.key}」',
            path: pointer(path, entry.key));
      }
      final name = 'field.$owner.${decl.key}';
      if (map.containsKey(decl.id) && map.containsKey(decl.key)) {
        throw RuleError('E_INPUT', '字段「${decl.key}」同时用字段 ID 和 key 给出了值',
            path: pointer(path, entry.key));
      }
      result[name] = decl.spec
          .convert(entry.value, pointer(path, entry.key), '字段「${decl.label}」');
    }
    return result;
  }
}
