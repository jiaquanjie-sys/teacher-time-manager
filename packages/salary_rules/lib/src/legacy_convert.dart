import 'errors.dart';
import 'json.dart';
import 'json_access.dart';
import 'rational.dart';

/// 官方规则包编号 → 版本、名称、是否支持学生自定义时薪，与 `rule-packs/official/*.ttmrule` 一致（测试核对）。
const Map<String, ({String version, String name, bool customRate})>
    officialPackages = {
  'official.grade-hourly': (version: '1.0.0', name: '年级时薪', customRate: true),
  'official.grade-hourly-overtime':
      (version: '1.0.0', name: '年级时薪 + 超课时', customRate: true),
  'official.wenxiaoxing-parttime':
      (version: '1.0.0', name: '文小星（兼职）', customRate: false),
  'official.ruixue': (version: '1.0.0', name: '睿学', customRate: false),
};

const String legacyDefaultInstitutionId = 'inst-default';
const String legacyRuixueInstitutionId = 'inst-ruixue';

/// 官方机构名称 → 内置机构 ID：用户自建机构同名时提示「可能是官方机构」。
const Map<String, String> officialInstitutionNames = {
  '文小星': legacyDefaultInstitutionId,
  '睿学': legacyRuixueInstitutionId,
  '睿学教育': legacyRuixueInstitutionId,
};

/// 转换结果没有官方规则包时可选的做法（D17）：暂时保留旧算法，或制作自制规则包。
const List<String> noPackageOptions = ['keep_legacy', 'user_package'];

/// 旧代码写死的兜底时薪（`grade_salary.dart` 的 `gradeHourlyRates`）：学生年级不在机构年级表时使用，
/// 其他年级为 0。
final Map<String, Rational> legacyFallbackHourly = {
  'junior_high': Rational.fromInt(80),
  'senior_1': Rational.fromInt(90),
  'senior_2': Rational.fromInt(95),
  'senior_3': Rational.fromInt(100),
};

const Map<String, String> _legacyGradeLabels = {
  'junior_high': '初中',
  'senior_1': '高一',
  'senior_2': '高二',
  'senior_3': '高三',
};

final Rational _three = Rational.fromInt(3);
final Rational _sixty = Rational.fromInt(60);

/// 把一个机构的旧计薪配置转换为官方规则包编号、版本与参数快照（任务 08）。
///
/// 输入为 JSON 结构（数据库列名原样）：
/// `{"institution": salary_institutions 行, "gradeRates": [salary_institution_grade_rates 行],
///   "students": [{"id", "gradeKey", "customHourlyRate"}], "studentGradeKeys": [年级代号]}`。
/// `students` 是归属本机构的学生（年级可含课次快照中的年级时用 `studentGradeKeys` 补充）。
/// 数字可以是数字或数字文本；`complex_salary_rule_json`、`student_hour_bonus_rule_json`
/// 为空串、空值或不是合法 JSON 时按未配置处理。
///
/// `status`：
/// - `converted`：给出 `package {id, version, name}` 与 `params`；规则包不支持自定义时薪而机构有
///   自定义时薪学生时，`needsReclassification` 列出这些学生（迁移助手请用户把他们归到支持的机构）；
/// - `no_official_package`：旧配置没有对应的官方规则包（例如开启了全职薪资计算），`reasons` 说明原因，
///   `options` 为可选做法（暂时保留旧算法 `keep_legacy`、制作自制规则包 `user_package`）。
Map<String, Object?> convertLegacyInstitution(Object? rawInput) {
  const path = '/input';
  final input = asObject(rawInput, path, '旧配置转换请求');
  checkKeys(input, const {'institution', 'gradeRates', 'students', 'studentGradeKeys'},
      path, '旧配置转换请求');
  final institution =
      asObject(input['institution'], pointer(path, 'institution'), '机构');
  final rateRows = input['gradeRates'] == null
      ? const <Object?>[]
      : asArray(input['gradeRates'], pointer(path, 'gradeRates'), 'gradeRates');
  final students = <_Student>[];
  if (input['students'] != null) {
    final list = asArray(input['students'], pointer(path, 'students'), 'students');
    for (var i = 0; i < list.length; i++) {
      final sPath = pointer(pointer(path, 'students'), i);
      final s = asObject(list[i], sPath, '学生');
      checkKeys(s, const {'id', 'gradeKey', 'customHourlyRate'}, sPath, '学生');
      students.add(_Student(requireString(s, 'id', sPath, '学生'),
          optionalString(s, 'gradeKey', sPath, '学生'), legacyNumber(s['customHourlyRate'])));
    }
  }
  final gradeKeys = <String>[
    for (final s in students)
      if (s.gradeKey != null) s.gradeKey!,
  ];
  if (input['studentGradeKeys'] != null) {
    final list = asArray(input['studentGradeKeys'],
        pointer(path, 'studentGradeKeys'), 'studentGradeKeys');
    for (var i = 0; i < list.length; i++) {
      final k = list[i];
      if (k is! String) {
        throw RuleError('E_SCHEMA', 'studentGradeKeys 必须是文本数组',
            path: pointer(pointer(path, 'studentGradeKeys'), i));
      }
      gradeKeys.add(k);
    }
  }
  return _Converter(institution, [
    for (var i = 0; i < rateRows.length; i++)
      _GradeRow.parse(
          asObject(rateRows[i], pointer(pointer(path, 'gradeRates'), i),
              '年级价格行'),
          pointer(pointer(path, 'gradeRates'), i)),
  ], [
    for (final k in gradeKeys.toSet()) k,
  ], students)
      .run();
}

class _Warning {
  _Warning(this.code, this.message);
  final String code;
  final String message;
  Map<String, Object?> toJson() => {'code': code, 'message': message};
}

class _Student {
  _Student(this.id, this.gradeKey, this.customHourlyRate);
  final String id;
  final String? gradeKey;
  final Rational? customHourlyRate;
}

/// 旧代码 `_jsonDouble` 的十进制版本：数字原样，文本按十进制（可含指数）解析，其他为 [fallback]。
Rational? legacyNumber(Object? value, [Rational? fallback]) {
  if (value is Rational) return value;
  if (value is int) return Rational.fromInt(value);
  if (value is double) {
    return value.isFinite ? _parseLenientDecimal(value.toString()) : fallback;
  }
  if (value is String) return _parseLenientDecimal(value.trim()) ?? fallback;
  return fallback;
}

final RegExp _lenientDecimal =
    RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d{1,4}))?$');

Rational? _parseLenientDecimal(String text) {
  final m = _lenientDecimal.firstMatch(text);
  if (m == null) return null;
  final intPart = m.group(2) ?? '';
  final fracPart = m.group(3) ?? '';
  if (intPart.isEmpty && fracPart.isEmpty) return null;
  var value = Rational(BigInt.parse('${intPart.isEmpty ? '0' : intPart}$fracPart'),
      BigInt.from(10).pow(fracPart.length));
  final exp = int.parse(m.group(4) ?? '0');
  final scale = Rational(BigInt.from(10).pow(exp.abs()));
  value = exp >= 0 ? value * scale : value / scale;
  return m.group(1) == '-' ? -value : value;
}

bool _legacyFlag(Object? value) {
  if (value is bool) return value;
  if (value is Rational) return !value.isZero;
  if (value is int) return value != 0;
  if (value is String) return value == '1' || value == 'true';
  return false;
}

String _text(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  return '$value';
}

class _GradeRow {
  _GradeRow(this.key, this.label, this.hourly, this.trial, this.reward,
      this.sortOrder);

  final String key;
  final String label;
  final Rational? hourly;
  final Rational? trial;
  final Rational? reward;
  final int sortOrder;

  static _GradeRow parse(Map<String, Object?> row, String path) {
    final key = _text(row['grade_level']);
    if (key.isEmpty) {
      throw RuleError('E_SCHEMA', '年级价格行缺少 grade_level',
          path: pointer(path, 'grade_level'));
    }
    final order = legacyNumber(row['sort_order']);
    return _GradeRow(
      key,
      _text(row['grade_label']),
      legacyNumber(row['hourly_rate']),
      // 旧仓库读取时 trial_rate 为空按 0（agenda_repository.listSalaryInstitutions）。
      legacyNumber(row['trial_rate'], Rational.zero),
      legacyNumber(row['conversion_reward_hours']),
      order?.toSafeInt() ?? 0,
    );
  }
}

class _Tier {
  _Tier(this.after, this.add);
  final Rational after;
  final Rational add;
}

class _BonusRule {
  _BonusRule(this.enabled, this.tiers, this.flat);
  final bool enabled;
  final List<_Tier> tiers;
  final Map<String, Rational>? flat;
  bool get usable => enabled && tiers.isNotEmpty;
  bool get flatActive => enabled && flat != null;
}

class _Converter {
  _Converter(this.row, this.rates, this.studentKeys, this.students);

  final Map<String, Object?> row;
  final List<_GradeRow> rates;
  final List<String> studentKeys;
  final List<_Student> students;
  final List<_Warning> warnings = [];
  final List<_Warning> reasons = [];

  late final String id = _text(row['id']);
  late final String kind = _text(row['salary_rule_kind']).trim();

  void warn(String code, String message) =>
      warnings.add(_Warning(code, message));

  Map<String, Object?>? _legacyJson(String column) {
    final text = _text(row[column]).trim();
    if (text.isEmpty) return null;
    try {
      final decoded = parseJson(text, source: column);
      if (decoded is Map<String, Object?>) return decoded;
      warn('W_LEGACY_JSON_INVALID', '$column 不是 JSON 对象，按未配置处理（与旧代码一致）');
    } on RuleError catch (e) {
      warn('W_LEGACY_JSON_INVALID', '$column 无法解析（${e.message}），按未配置处理');
    }
    return null;
  }

  _BonusRule? _bonusRule() {
    final json = _legacyJson('student_hour_bonus_rule_json');
    if (json == null) return null;
    final tiers = <_Tier>[];
    final raw = json['tiers'];
    if (raw is List<Object?>) {
      for (final t in raw) {
        if (t is! Map<String, Object?>) continue;
        final after = legacyNumber(t['afterHours'], Rational.zero)!;
        final add = legacyNumber(t['addPerHour'], Rational.zero)!;
        if (after.isNegative || add.isNegative) continue;
        tiers.add(_Tier(after, add));
      }
    }
    tiers.sort((a, b) => a.after.compareTo(b.after));
    Map<String, Rational>? flat;
    final flatRaw = json['trialFlat'];
    if (flatRaw is Map<String, Object?>) {
      flat = {
        for (final k in const [
          'newSignConverted',
          'newSignUnconverted',
          'expandConverted',
          'expandUnconverted'
        ])
          k: legacyNumber(flatRaw[k], Rational.zero)!,
      };
    }
    return _BonusRule(json['enabled'] == true, tiers, flat);
  }

  /// 旧代码 `ComplexSalaryRule.isUsable`：未写 enabled 视为开启、任务课时不为负、至少一档底薪。
  bool _fulltimeUsable() {
    final json = _legacyJson('complex_salary_rule_json');
    if (json == null) return false;
    final base = json['baseTiers'];
    final hasTier =
        base is List<Object?> && base.whereType<Map<String, Object?>>().isNotEmpty;
    return json['enabled'] != false &&
        !legacyNumber(json['taskHours'], Rational.zero)!.isNegative &&
        hasTier;
  }

  Map<String, Object?> run() {
    final bonus = _bonusRule();
    final fulltime = _fulltimeUsable();
    final overtimeFlag = _legacyFlag(row['overtime_bonus_enabled']);
    final quota = legacyNumber(row['monthly_hour_quota']);
    final overtimeActive =
        overtimeFlag && quota != null && quota > Rational.zero && !fulltime;
    final bonusActive = bonus != null && (bonus.usable || bonus.flatActive);
    final legacyKind = kind == 'fulltime' ? 'parttime_fulltime' : kind;

    String? packageId;
    if (fulltime) {
      reasons.add(_Warning('N_FULLTIME',
          '开启了全职薪资计算（底薪 + 任务课时 + 阶梯）。全职算法没有官方规则包：可以暂时保留旧算法，或制作自制规则包后绑定'));
      if (bonusActive) {
        reasons.add(_Warning('N_COMBINATION', '同时启用了学生累计课时加价和全职薪资计算'));
      }
    } else if (bonusActive) {
      packageId = 'official.ruixue';
      if (overtimeActive) {
        reasons.add(_Warning('N_COMBINATION',
            '同时启用了学生累计课时加价和超课时奖励，没有对应的单个官方规则包'));
        packageId = null;
      } else if (id != legacyRuixueInstitutionId) {
        warn('W_NOT_BUILTIN', '该机构不是内置睿学，但配置了学生累计课时加价，按「睿学」官方规则包转换，请确认');
      }
    } else if (id == legacyDefaultInstitutionId) {
      packageId = 'official.wenxiaoxing-parttime';
    } else if (overtimeActive) {
      packageId = 'official.grade-hourly-overtime';
    } else {
      packageId = 'official.grade-hourly';
    }
    if (packageId != null &&
        legacyKind == 'parttime_fulltime' &&
        id != legacyDefaultInstitutionId) {
      warn('W_PARTTIME_AS_GENERIC',
          '用户自建的兼职/全职切换型机构，全职未开启：按通用「${officialPackages[packageId]!.name}」规则包转换；全职算法没有官方规则包，以后要开启全职时需暂留旧算法或制作自制规则包');
    }
    if (id == legacyRuixueInstitutionId && !bonusActive && packageId != null) {
      warn('W_KIND_MISMATCH', '内置睿学的累计课时加价规则未启用，旧代码按年级时薪计薪，按通用规则包转换');
    }
    final expectedKind = switch (packageId) {
      'official.ruixue' => 'student_hour_bonus',
      'official.wenxiaoxing-parttime' => 'parttime_fulltime',
      _ => null,
    };
    if (expectedKind != null &&
        legacyKind.isNotEmpty &&
        legacyKind != expectedKind) {
      warn('W_KIND_MISMATCH',
          '机构规则类型为「$legacyKind」，但旧代码实际按${officialPackages[packageId]!.name}的配置计薪，按实际配置转换');
    }

    final name = _text(row['name']).trim();
    final officialId = officialInstitutionNames[name];
    final possibleOfficialMatch = officialId != null && officialId != id
        ? {
            'name': name,
            'institutionId': officialId,
            'message': '机构名称与官方机构「$name」相同，可能就是该官方机构；迁移时可询问是否关联到官方机构（关联后按官方机构的规则包与评价身份）',
          }
        : null;

    final grades = _grades();
    final needsReclassification = <Map<String, Object?>>[];
    final pkg = packageId == null ? null : officialPackages[packageId]!;
    if (pkg != null && !pkg.customRate) {
      for (final s in students) {
        final rate = s.customHourlyRate;
        if (rate == null || rate.isNegative) continue;
        needsReclassification.add({
          'studentId': s.id,
          'customHourlyRate': rate,
          'message': '学生有自定义时薪 ${rate.toCanonicalString()} 元/小时，「${pkg.name}」规则包不使用自定义时薪；请把该生归到规则支持自定义时薪的机构（例如通用「年级时薪」）',
        });
      }
      if (needsReclassification.isNotEmpty) {
        warn('W_NEEDS_RECLASSIFICATION',
            '${needsReclassification.length} 名学生有自定义时薪，需要先归到支持自定义时薪的机构规则');
      }
    }

    Map<String, Object?>? params;
    if (packageId != null) {
      params = {
        'grades': grades.table,
        if (pkg!.customRate) 'customTrialDivisor': Rational.fromInt(3),
        'noShowRate': Rational.fromInt(50),
        'trialNoShowRate': Rational.zero,
        'rewardNoShowRate': Rational.zero,
      };
      switch (packageId) {
        case 'official.ruixue':
          params.addAll(_ruixueParams(bonus!));
        case 'official.wenxiaoxing-parttime':
          params['overtimeEnabled'] = overtimeFlag;
          params.addAll(_overtimeParams(quota));
        case 'official.grade-hourly-overtime':
          params['overtimeEnabled'] = true;
          params.addAll(_overtimeParams(quota));
      }
    }

    return {
      'institutionId': id,
      'legacyKind': kind,
      'status': packageId == null ? 'no_official_package' : 'converted',
      'package': pkg == null
          ? null
          : {'id': packageId, 'version': pkg.version, 'name': pkg.name},
      'params': params,
      'features': {
        'studentHourBonus': bonus?.usable == true,
        'trialFlat': bonus?.flatActive == true,
        'fulltime': fulltime,
        'overtime': overtimeActive,
      },
      'grades': grades.list,
      'needsReclassification': needsReclassification,
      'possibleOfficialMatch': possibleOfficialMatch,
      'warnings': [for (final w in warnings) w.toJson()],
      'reasons': [for (final w in reasons) w.toJson()],
      'options': packageId == null ? noPackageOptions : const <String>[],
    };
  }

  // ------------------------------------------------------------ 年级价格表

  _Grades _grades() {
    final table = <String, Object?>{};
    final list = <Map<String, Object?>>[];
    final sorted = [...rates]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final r in sorted) {
      if (table.containsKey(r.key)) {
        warn('W_DUPLICATE_GRADE', '年级代号「${r.key}」重复，只保留第一行');
        continue;
      }
      var hourly = r.hourly;
      if (hourly == null || hourly.isNegative) {
        hourly = legacyFallbackHourly[r.key] ?? Rational.zero;
        warn('W_NEGATIVE', '年级「${r.key}」的时薪无效，旧代码改用兜底价 ${hourly.toCanonicalString()}');
      }
      var trial = r.trial!;
      if (trial.isNegative) {
        trial = (hourly / _three).roundHalfAwayFromZero(2);
        warn('W_NEGATIVE', '年级「${r.key}」的试听价为负数，旧代码改用时薪的三分之一 ${trial.toCanonicalString()}');
      } else if ((trial.decimalScale ?? 99) > 2) {
        // 旧代码按 roundMoney(试听价) 计薪，先取整到分与旧金额相同。
        trial = trial.roundHalfAwayFromZero(2);
      }
      var reward = r.reward ?? Rational.zero;
      if (reward.isNegative) {
        reward = Rational.zero;
        warn('W_NEGATIVE', '年级「${r.key}」的转化奖励课时为负数，旧代码不发奖励，按 0 转换');
      } else if ((reward.decimalScale ?? 99) > 4) {
        final rounded = reward.roundHalfAwayFromZero(4);
        if ((reward * _sixty).roundHalfAwayFromZero(0) !=
            (rounded * _sixty).roundHalfAwayFromZero(0)) {
          warn('W_PRECISION', '年级「${r.key}」的转化奖励课时 ${reward.toCanonicalString()} 超过 4 位小数，取整后奖励课分钟数会变化，请核对');
        }
        reward = rounded;
      }
      if ((hourly.decimalScale ?? 99) > 2) {
        warn('W_PRECISION',
            '年级「${r.key}」的正式课时薪 ${hourly.toCanonicalString()} 超过 2 位小数，官方规则包不接受，请核对');
      }
      table[r.key] = {'hourly': hourly, 'trial': trial, 'rewardHours': reward};
      list.add({
        'key': r.key,
        'label': r.label.isEmpty ? r.key : r.label,
        'sortOrder': Rational.fromInt(r.sortOrder),
        'synthesized': false,
      });
    }
    var order = sorted.isEmpty ? 0 : sorted.last.sortOrder;
    for (final key in [...studentKeys]..sort()) {
      if (table.containsKey(key)) continue;
      final hourly = legacyFallbackHourly[key] ?? Rational.zero;
      table[key] = {
        'hourly': hourly,
        'trial': (hourly / _three).roundHalfAwayFromZero(2),
        'rewardHours': Rational.zero,
      };
      list.add({
        'key': key,
        'label': _legacyGradeLabels[key] ?? key,
        'sortOrder': Rational.fromInt(++order),
        'synthesized': true,
      });
      warn('W_SYNTHESIZED_GRADE',
          '学生年级「$key」不在机构年级表中，旧代码按兜底时薪 ${hourly.toCanonicalString()} 元计薪（试听为其三分之一、无转化奖励），已补入年级表');
    }
    return _Grades(table, list);
  }

  // ------------------------------------------------------------ 超课时

  Map<String, Object?> _overtimeParams(Rational? quota) {
    var perHour = legacyNumber(row['overtime_bonus_per_hour'], Rational.zero)!;
    if (perHour.isNegative) {
      warn('W_NEGATIVE', '超课时每小时加价为负数，官方规则包不接受，按 0 转换，请核对');
      perHour = Rational.zero;
    }
    var q = quota ?? Rational.zero;
    if (q.isNegative) q = Rational.zero;
    return {
      'monthlyQuota': q,
      'overtimePerHour': perHour,
      'overtimeScope': _text(row['overtime_bonus_scope']) == 'all_hours'
          ? 'all_hours'
          : 'excess_only',
    };
  }

  // ------------------------------------------------------------ 睿学

  Map<String, Object?> _ruixueParams(_BonusRule bonus) {
    final merged = <Rational, Rational>{};
    for (final t in bonus.tiers) {
      merged[t.after] = (merged[t.after] ?? Rational.zero) + t.add;
    }
    if (merged.length < bonus.tiers.length) {
      warn('W_TIER_MERGED', '累计课时加价有门槛相同的档位，旧代码叠加计算，已合并为一档');
    }
    final keys = merged.keys.toList()..sort();
    final flat = bonus.flat;
    return {
      'bonusTiers': [
        for (final k in keys) {'from': k, 'add': merged[k]},
      ],
      'trialFlatEnabled': flat != null,
      'flatNewSignConverted': flat?['newSignConverted'] ?? Rational.fromInt(80),
      'flatNewSignUnconverted':
          flat?['newSignUnconverted'] ?? Rational.fromInt(30),
      'flatExpandConverted': flat?['expandConverted'] ?? Rational.fromInt(50),
      'flatExpandUnconverted':
          flat?['expandUnconverted'] ?? Rational.fromInt(30),
    };
  }
}

class _Grades {
  _Grades(this.table, this.list);
  final Map<String, Object?> table;
  final List<Map<String, Object?>> list;
}
