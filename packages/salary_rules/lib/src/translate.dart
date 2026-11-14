import 'errors.dart';
import 'expr.dart';
import 'lines.dart';
import 'obligation_template.dart';
import 'package.dart';
import 'params.dart';
import 'period_definition.dart';
import 'rational.dart';
import 'test_runner.dart';
import 'values.dart';

/// 框架数据的中文名称（第三道把关「中文回译」使用）。
const Map<String, String> dataLabels = {
  'lesson.id': '课次 ID',
  'lesson.type': '课型',
  'lesson.noShow': '是否鸽子课',
  'lesson.minutes': '时长（分钟）',
  'lesson.hours': '课时（小时）',
  'lesson.date': '上课日期',
  'lesson.weekday': '星期几（1 为星期一）',
  'lesson.startTime': '开始时间',
  'lesson.timezone': '课次时区',
  'lesson.utc': '上课时刻（UTC）',
  'lesson.rewardHours': '奖励课时',
  'lesson.institutionId': '课次所属机构 ID',
  'grade.key': '年级代号',
  'grade.label': '年级名称',
  'student.id': '学生 ID',
  'student.customHourlyRate': '学生自定义时薪',
  'student.priorRegularHours': '本节课之前该生的累计正式课时（不分机构）',
  'student.priorRegularHoursHere': '本节课之前该生在本机构的累计正式课时',
  'student.priorRegularHoursGroup': '本节课之前该生在本计薪组的累计正式课时',
  'trial.kind': '试听类型',
  'trial.converted': '试听是否已转化',
  'institution.id': '机构 ID',
  'event.id': '事件 ID',
  'event.type': '事件类型',
  'event.date': '事件日期',
  'obligation.id': '权益 ID',
  'obligation.unit': '权益单位',
  'obligation.total': '权益总量',
  'obligation.remaining': '权益剩余量',
  'obligation.createdDate': '权益创建日期',
  'obligation.triggerCount': '权益已触发次数',
  'obligation.redeemedCount': '权益已兑现期数',
  'period.key': '期间标识',
  'period.start': '期间开始日',
  'period.end': '期间结束日（不含）',
  'period.type': '期间类型',
  'period.timezone': '期间时区',
  'period.lessons': '本期间本机构的课次',
  'period.groupLessons': '本期间本计薪组的课次',
  'period.events': '本期间的业务事件',
  'month.key': '月份',
  'month.lessons': '当月课次',
  'group.id': '计薪组 ID',
  'normalAmount': '这节课按本课型正常上课的金额',
  'regularAmount': '这节课按正式课分支计算的金额',
};

const Map<String, String> _itemLabels = {
  'id': '该项的 ID',
  'type': '该事件的类型',
  'date': '该事件的日期',
  'studentId': '该事件的学生 ID',
  'obligationId': '该事件的权益 ID',
  'units': '该事件的数量',
  'key': '该项的键',
  'value': '该项的合计',
  'quantity': '该段的数量',
  'from': '该段的起点',
  'to': '该段的终点',
  'rate': '该段的单价',
  'amount': '该段的金额',
  'band.index': '该段所在区间的序号（从 0 起）',
  'band.from': '该段所在区间的起点',
  'band.to': '该段所在区间的终点',
};

const Map<String, Map<String, String>> _valueLabels = {
  'lesson.type': {
    'regular': '正式课',
    'trial': '试听课',
    'conversion_reward': '转化奖励课',
  },
  'trial.kind': {'new_sign': '新签', 'expand': '扩科'},
};

const Map<String, String> _branchDescriptions = {
  'regular': '适用于未标记鸽子课的正式课',
  'trial': '适用于未标记鸽子课的试听课',
  'conversionReward': '适用于未标记鸽子课的转化奖励课',
  'noShow': '适用于标记为鸽子课的任何课型',
};

const Map<String, String> _kindLabels = {
  'base': '普通明细，不得为负',
  'adjustment': '调整，允许为负',
  'deduction': '扣款，允许为负',
  'reversal': '冲销，允许为负',
};

const Map<String, String> _settlementLabels = {
  'realtime': '实时计算，不结算锁定',
  'lock_on_settle': '结算后锁定',
  'lock_on_period_end': '期间结束并过宽限天数后由服务器锁定',
};

const Map<String, String> _ownerLabels = {
  'student': '学生',
  'lesson': '课次',
  'institution': '机构',
  'period': '结算期间',
};

const Map<String, String> _stageLabels = {
  'session': '单节课',
  'sessions': '批量课次',
  'period': '期间',
  'month': '月度',
  'obligations': '延迟权益',
};

/// 把规则包逐项翻译成中文说明（第三道把关）。
///
/// 结果由规则内容唯一决定：定义按名称排序，单节课分支按固定顺序，数组保持原顺序；
/// 每个参数、自定义字段、定义、分支、明细、档位、权益与期间设置都会出现。
/// 不追求文笔，只求与规则包逐条对应、不遗漏。
List<String> translatePackage(RulePackage package) =>
    _Translator(package).run();

class _Translator {
  _Translator(this.package);

  final RulePackage package;
  final List<String> out = [];

  List<String> run() {
    final source = package.source ?? 'user';
    out.add('规则包「${package.name}」：ID ${package.id}，版本 ${package.version}，'
        '规则语言 1，来源 $source（${source == 'official' ? '官方' : '非官方'}）'
        '${package.scope == 'group' ? '，计薪组级规则（读取计薪组内全部机构的课次）' : '，机构级规则'}。');
    final description = package.value['description'];
    if (description is String && description.isNotEmpty) {
      out.add('作者说明（原文，不参与计算）：$description');
    }
    out.add('以下是按规则内容逐条生成的中文说明：');
    _parameters();
    _fields();
    _definitions();
    _session();
    _obligations();
    _period();
    _tests();
    return out;
  }

  void _section(String title) => out.add(title);

  void _parameters() {
    _section('一、参数（老师填写）');
    if (package.parameters.isEmpty) {
      out.add('  无参数。');
      return;
    }
    var i = 0;
    for (final p in package.parameters.values) {
      i++;
      out.add(
          '  $i. ${p.key}「${p.label}」：${_paramShape(p)}；${_paramDefault(p)}。');
    }
  }

  String _paramShape(ParamDecl p) {
    switch (p.type) {
      case 'grade_columns':
        return '年级表（年级由机构设置），每个年级填写：'
            '${p.columns.values.map((c) => '${c.key}「${c.label}」（${_spec(c.spec)}）').join('、')}';
      case 'tiers':
        final fields = p.tierFields;
        return '档位表（可增删档；每档 from 含本值、to 不含本值）'
            '${fields == null ? '' : '，每档字段：${fields.entries.map((f) => '${f.key}（${_spec(f.value)}）').join('、')}'}';
      default:
        return _spec(p.spec!);
    }
  }

  String _spec(ScalarSpec spec) {
    final parts = <String>[scalarTypeLabels[spec.type] ?? spec.type];
    if (numericTypes.contains(spec.type)) {
      parts.add('最多 ${spec.scale ?? defaultScales[spec.type]} 位小数');
      if (spec.min != null) parts.add('不小于 ${spec.min!.toCanonicalString()}');
      if (spec.max != null) parts.add('不大于 ${spec.max!.toCanonicalString()}');
    }
    if (spec.options != null) parts.add('可选：${spec.options!.join('、')}');
    return parts.join('，');
  }

  String _paramDefault(ParamDecl p) {
    if (!p.hasDefault || p.defaultValue == null) return '没有默认值，必须填写';
    final v = p.defaultValue;
    if (v is GradeTable) {
      if (v.rows.isEmpty) return '默认未预填任何年级';
      final keys = v.rows.keys.toList()..sort();
      return '默认：${keys.map((k) => '$k（${_cells(v.rows[k]!)}）').join('；')}';
    }
    if (v is Tiers) return '默认：${_tierList(v)}';
    return '默认 ${_value(v)}';
  }

  String _cells(Map<String, Object?> row) {
    final keys = row.keys.toList()..sort();
    return keys.map((k) => '$k ${_value(row[k])}').join('、');
  }

  String _tierList(Tiers tiers) {
    if (tiers.tiers.isEmpty) return '没有任何档';
    return [
      for (final t in tiers.tiers)
        '第 ${t.index + 1} 档 from ${t.from.toCanonicalString()}'
            '${t.to == null ? '' : '、to ${t.to!.toCanonicalString()}'}'
            '${t.fields.isEmpty ? '' : '、${_cells(t.fields)}'}',
    ].join('；');
  }

  void _fields() {
    if (package.fields.isEmpty) return;
    _section('二、自定义字段');
    for (final f in package.fields.values) {
      out.add('  ${f.key}「${f.label}」：记录在${_ownerLabels[f.owner]}上，'
          '${_spec(f.spec)}，稳定字段 ID ${f.id}。');
    }
  }

  void _definitions() {
    if (package.definitions.isEmpty) return;
    _section('三、公共定义（可被多处引用，记作〔定义 名称〕）');
    final names = package.definitions.keys.toList()..sort();
    for (final name in names) {
      out.add('  〔定义 $name〕 = ${_expr(package.definitions[name]!)}。');
    }
  }

  void _session() {
    _section('四、单节课');
    if (package.sessionBranches.isEmpty) {
      out.add('  没有单节课阶段：每节课都不按课计薪。');
      return;
    }
    for (final name in sessionBranchLabels.keys) {
      final branch = package.sessionBranches[name];
      if (branch == null) {
        out.add(name == 'noShow'
            ? '  未声明鸽子课分支：任何课型的鸽子课都没有薪资。'
            : '  未声明${sessionBranchLabels[name]}：${_branchDescriptions[name]}无法计价（报错）。');
        continue;
      }
      out.add(
          '  ${sessionBranchLabels[name]}（${_branchDescriptions[name]}）输出：');
      for (final line in branch.lines) {
        out.add('    · ${_line(line)}');
      }
    }
  }

  String _line(LineDecl line) {
    final parts = <String>[
      '明细「${line.label}」（lineId ${line.lineId}，${_kindLabels[line.kind]}）'
          '金额 = ${_expr(line.amount.expr)}，最终按四舍五入（远离零）取整到分',
    ];
    if (line.when != null) parts.add('仅当 ${_expr(line.when!.expr)} 时输出这条明细');
    if (line.reasonText != null) parts.add('原因：${line.reasonText}');
    if (line.reason != null) parts.add('原因 = ${_expr(line.reason!.expr)}');
    if (line.detail != null) parts.add('附带明细数据 = ${_expr(line.detail!.expr)}');
    if (line.settlement != null) {
      parts.add(line.effectiveMode == 'replace'
          ? '方式：替代按课计薪（被替代的单节明细不再发放，改发这条金额）'
          : '方式：在按课计薪之外另加');
      parts.add('结算方式：${_settlementLabels[line.settlement]}');
    }
    return '${parts.join('；')}。';
  }

  void _obligations() {
    if (package.obligations.isEmpty) return;
    _section('五、延迟权益');
    for (final t in package.obligations) {
      out.add('  ${_obligation(t)}');
    }
  }

  String _obligation(ObligationTemplate t) {
    final shorthand =
        t.path == '/conversionReward' ? '（由 conversionReward 简写生成）' : '';
    final on = t.on == 'trial_converted' ? '试听转化' : '完成课次';
    final unit = t.unit == 'hours' ? '小时' : '元';
    final parts = <String>[
      '权益「${t.id}」$shorthand：发生「$on」事件'
          '${t.when == null ? '' : '且 ${_expr(t.when!.expr)}'}时创建，'
          '权益值 = ${_expr(t.value.expr)}（单位：$unit；为 0 时不创建）',
      t.immediate
          ? '创建后立即一次兑现'
          : '自创建后第 ${t.nth} 次满足条件的「完成课次」事件起兑现'
              '${t.triggerWhen == null ? '' : '（条件：${_expr(t.triggerWhen!.expr)}）'}，'
              '共分 ${t.installments} 期、每次符合条件的事件兑现一期，每次事件最多兑现 ${t.maxPerEvent} 项',
      '兑现时按${sessionBranchLabels[t.redeemAs]}计价，'
          '${t.pricingVersion == 'origin' ? '使用创建时的规则修订与学生资料（origin）' : '使用兑现时的规则修订与学生资料（current）'}',
      t.settlement == 'per_lesson'
          ? '兑现金额像单节课一样由老师单独结算（per_lesson）'
          : '兑现金额不单独结算，随所在期间锁定或结算（with_period）',
      t.expiryDays == null ? '永不过期' : '自创建日起第 ${t.expiryDays} 天起过期，剩余作废',
      if (t.cancelWhen != null) '满足 ${_expr(t.cancelWhen!.expr)} 时取消',
      '来源删除时${_policy(t.policies['onSourceDeleted']!)}，'
          '学生换机构时${_policy(t.policies['onStudentMoved']!)}，'
          '规则升级时${_policy(t.policies['onRuleUpgrade']!)}，'
          '到期后${_policy(t.policies['onExpired']!)}，'
          '已结算的兑现在来源删除时${_policy(t.policies['onSettled']!)}',
    ];
    return '${parts.join('；')}。';
  }

  String _policy(String value) => const {
        'cancel': '取消',
        'keep': '保留',
        'forfeit': '作废',
        'reverse': '冲销',
      }[value]!;

  void _period() {
    final def = package.periodDefinition;
    final stage = package.period;
    if (def == null && stage == null) return;
    _section('六、期间汇总');
    if (def != null) out.add('  期间：${_periodDefinition(def)}。');
    if (stage == null) {
      out.add('  只声明了期间定义，没有期间明细。');
      return;
    }
    for (final rule in stage.replaces) {
      out.add('  替代按课计薪：满足 ${_expr(rule.when.expr, itemOf: '该课次')} 的课次，'
          '其单节明细 ${rule.sessionLineIds.join('、')} 不再按课发放，改由本期间金额替代。');
    }
    for (final line in stage.lines) {
      out.add('  · ${_line(line)}');
    }
  }

  String _periodDefinition(PeriodDefinition def) {
    final type = switch (def.type) {
      'calendar_week' => '自然周（${weekdayLabel(def.weekStart!)}起）',
      'calendar_month' => '自然月',
      'calendar_quarter' => '自然季度',
      'fixed_cycle' => '每月 ${def.startDay} 日开账的固定周期（当月没有该日时取月末）',
      _ => '截至某日的最近 ${def.days} 天（滚动）',
    };
    final zone = def.timezone == 'account_frozen'
        ? '按课次记课时冻结的本地日期归期（account_frozen）'
        : '时区 ${def.timezone}';
    return [
      type,
      '本地日期半开区间 [开始, 结束)',
      zone,
      if (def.closeDelayDays != null) '期间结束后宽限 ${def.closeDelayDays} 天',
    ].join('，');
  }

  void _tests() {
    _section('七、测试样例');
    final semantic = package.semanticParams;
    out.add(semantic == null
        ? '  未提供平台语义测试参数（semanticParams；官方包与投稿包必填）。'
        : '  平台语义测试参数（semanticParams，只用于平台检查，不参与计薪）：'
            '${(semantic.keys.toList()..sort()).join('、')}。');
    if (package.tests.isEmpty) {
      out.add('  没有测试样例。');
      return;
    }
    for (var i = 0; i < package.tests.length; i++) {
      final test = package.tests[i];
      final name = test is Map<String, Object?> && test['name'] is String
          ? test['name'] as String
          : '第 ${i + 1} 条';
      final stage = testStageOf(test);
      final expectsError =
          test is Map<String, Object?> && test['expectError'] != null;
      out.add('  ${i + 1}. 「$name」（${_stageLabels[stage] ?? '未知阶段'}'
          '${expectsError ? '，预期报错 ${(test as Map)['expectError']}' : ''}）');
    }
  }

  // --------------------------------------------------------------- 表达式

  String _expr(Expr e, {String itemOf = '该项'}) =>
      _Expression(this, itemOf).render(e);

  String _value(Object? v) {
    if (v == null) return '空';
    if (v is Rational) return v.toCanonicalString();
    if (v is bool) return v ? '是' : '否';
    if (v is String) return '「$v」';
    if (v is Tiers) return '〔${_tierList(v)}〕';
    return '$v';
  }
}

String weekdayLabel(int isoWeekday) =>
    '星期${const ['一', '二', '三', '四', '五', '六', '日'][isoWeekday - 1]}';

class _Expression {
  _Expression(this.t, this.itemOf);

  final _Translator t;
  final String itemOf;

  RulePackage get package => t.package;

  String render(Expr e) {
    switch (e) {
      case LiteralExpr():
        return t._value(e.value);
      case VarExpr():
        return _var(e);
      case ParamExpr():
        return _param(e.key);
      case RefExpr():
        return '〔定义 ${e.name}〕';
      case ArithExpr():
        return _arith(e);
      case RoundMoneyExpr():
        return '四舍五入到分（${render(e.arg)}）';
      case CompareExpr():
        return _compare(e);
      case LogicExpr():
        return e.args.map(_operand).join(e.op == 'and' ? ' 且 ' : ' 或 ');
      case NotExpr():
        final arg = e.arg;
        if (arg is IsEmptyExpr) return '${_operand(arg.arg)} 不为空';
        if (arg is VarExpr) return '${_var(arg)} 为否';
        return '并非（${render(arg)}）';
      case IsEmptyExpr():
        return '${_operand(e.arg)} 为空';
      case IfExpr():
        final parts = <String>[];
        for (var i = 0; i < e.conditions.length; i++) {
          parts.add(
              '${i == 0 ? '如果' : '否则如果'} ${render(e.conditions[i])}，则 ${render(e.values[i])}');
        }
        parts.add('否则 ${render(e.otherwise)}');
        return parts.join('；');
      case CaseExpr():
        final subject = e.subject;
        final labels =
            subject is VarExpr ? _valueLabels[_dataName(subject)] : null;
        final parts = <String>[
          for (var i = 0; i < e.matches.length; i++)
            '为 ${_match(e.matches[i], labels)} 时 ${render(e.values[i])}',
          e.otherwise == null
              ? '其他值时报错（没有匹配的分支）'
              : '其他值时 ${render(e.otherwise!)}',
        ];
        return '按 ${_operand(subject)} 取值：${parts.join('；')}';
      case LookupExpr():
        return _lookup(e);
      case TierPickExpr():
        return '看 ${_operand(e.value)} 落在 ${_tiers(e.tierArg)} 的哪一档'
            '（各档区间为 [from, to 或下一档 from)，最后一档不写 to 时没有上限），取该档的「${e.field}」';
      case TieredExpr():
        return _tiered(e);
      case SegmentedExpr():
        return '从累计 ${_operand(e.start)} 起、长度 ${_operand(e.length)} 的区间分段计价：'
            '每段单价 = ${_operand(e.base)} + 段起点处已达到门槛（≥ from，to 不含）的各档 add 之和，'
            '区间只在严格落在其中的档位门槛处拆段，各段金额相加；档位 ${_tiers(e.tierArg)}';
      case SumExpr():
        final inner = _inner(e.collection);
        return '对 ${_operand(e.collection)} 中${inner._where(e.condition)}，'
            '求 ${inner._operand(e.value)} 之和';
      case CountExpr():
        final inner = _inner(e.collection);
        return '${_operand(e.collection)} 中${inner._where(e.condition, counting: true)}的项数';
      case GroupSumExpr():
        final inner = _inner(e.collection);
        return '对 ${_operand(e.collection)} 中${inner._where(e.condition)}，'
            '按 ${inner._operand(e.key)} 分组求 ${inner._operand(e.value)} 之和（结果按键排序）';
      case AllocateExpr():
        return '把 ${_operand(e.groups)} 的各组数量按单价 ${_operand(e.price)} 从低到高'
            '（同价按键排序）依次排在从 0 开始的数量轴上，与区间表 ${_tiers(e.bands)} 求交'
            '（区间必须从 0 起连续覆盖全部数量），每段金额 = 该段数量 × ${_operand(e.rate)}，得到分段集合';
      case TiersLiteralExpr():
        return '〔${t._tierList(e.value)}〕';
    }
    throw RuleError('E_INTERNAL', '中文回译不支持节点「${e.op}」', path: e.path);
  }

  String _operand(Expr e) {
    final atomic = e is LiteralExpr ||
        e is VarExpr ||
        e is ParamExpr ||
        e is RefExpr ||
        e is RoundMoneyExpr ||
        e is TiersLiteralExpr ||
        (e is ArithExpr && (e.op == 'min' || e.op == 'max'));
    final text = render(e);
    return atomic ? text : '（$text）';
  }

  String _dataName(VarExpr v) => v.name;

  String _var(VarExpr v) {
    final name = v.name;
    if (name.startsWith('field.')) {
      final rest = name.substring(6);
      final decl = package.fields[rest];
      final owner = _ownerLabels[rest.split('.').first]!;
      final label = decl == null ? rest : '「${decl.label}」';
      return v.isItem ? '$itemOf$owner的自定义字段$label' : '$owner的自定义字段$label';
    }
    if (!v.isItem) return dataLabels[name] ?? name;
    if (name.startsWith('lines.')) {
      return '$itemOf已确认的单节明细 ${name.substring(6)} 的金额';
    }
    if (dataLabels.containsKey(name)) return '$itemOf的${dataLabels[name]}';
    if (name.startsWith('band.') && !_itemLabels.containsKey(name)) {
      return '该段所在区间的「${name.substring(5)}」';
    }
    return _itemLabels[name] ?? 'item.$name';
  }

  String _param(String key) {
    final decl = package.parameters[key];
    if (decl == null) return '参数 $key';
    return switch (decl.type) {
      'tiers' => '档位参数「${decl.label}」',
      'grade_columns' => '年级表「${decl.label}」',
      _ => '参数「${decl.label}」',
    };
  }

  String _arith(ArithExpr e) {
    if (e.op == 'min' || e.op == 'max') {
      return '${e.op == 'min' ? '取较小值' : '取较大值'}（${e.args.map(render).join('，')}）';
    }
    if (e.op == '-' && e.args.length == 1)
      return '负的 ${_operand(e.args.single)}';
    const symbols = {'+': ' + ', '-': ' − ', '*': ' × ', '/': ' ÷ '};
    return e.args.map(_operand).join(symbols[e.op]!);
  }

  String _compare(CompareExpr e) {
    const symbols = {
      '==': '＝',
      '!=': '≠',
      '>': '>',
      '>=': '≥',
      '<': '<',
      '<=': '≤',
    };
    String side(Expr self, Expr other) {
      if (self is LiteralExpr && self.value is String && other is VarExpr) {
        final labels = _valueLabels[_dataName(other)];
        return _match(self.value!, labels);
      }
      return _operand(self);
    }

    return '${side(e.left, e.right)} ${symbols[e.op]} ${side(e.right, e.left)}';
  }

  String _match(Object value, Map<String, String>? labels) {
    if (value is String && labels != null && labels.containsKey(value)) {
      return '${labels[value]}（$value）';
    }
    return t._value(value);
  }

  String _lookup(LookupExpr e) {
    final decl = package.parameters[e.table];
    final key = e.key;
    final grade = key is VarExpr && key.name == 'grade.key' && !key.isItem
        ? '当前年级'
        : '年级 ${_operand(key)}';
    final column = e.column;
    String columnText;
    if (column is LiteralExpr && column.value is String) {
      final c = decl?.columns[column.value];
      columnText = c == null ? '「${column.value}」' : '「${c.label}」（${c.key}）';
    } else {
      columnText = '列 ${_operand(column)}';
    }
    return '年级表「${decl?.label ?? e.table}」中$grade的$columnText（没有该年级或未填写时报错）';
  }

  /// 集合汇总内层（条件、取值）中 `item` 的称呼随集合类型变化。
  _Expression _inner(Expr collection) => _Expression(
      t,
      switch (collection.collectionKind) {
        'lessons' => '该课次',
        'events' => '该事件',
        'entries' => '该组',
        'pieces' => '该段',
        _ => '该项',
      });

  String _where(Expr condition, {bool counting = false}) {
    if (condition is LiteralExpr && condition.value == true) {
      return counting ? '全部' : '的全部项';
    }
    final text = render(condition);
    return counting ? '满足〔$text〕' : '满足〔$text〕的各项';
  }

  String _tiers(Expr e) {
    if (e is ParamExpr) {
      final decl = package.parameters[e.key];
      final v = decl?.defaultValue;
      return '${_param(e.key)}${v is Tiers ? '（默认：${t._tierList(v)}）' : ''}';
    }
    return _operand(e);
  }

  String _tiered(TieredExpr e) {
    final unit = _unitOf(e.value);
    final mode = e.excessOnly
        ? '仅超出部分：每档计入 from（含）到 to（不含，不写 to 则不封顶）区间内的数量 × 该档 add，各档相加'
        : '全部数量：数值落在某档 [from, to) 内时，全部数量 × 该档 add，多档叠加';
    final arg = e.tierArg;
    final tiers = _tierValues(arg);
    final name = arg is ParamExpr
        ? _param(arg.key)
        : (arg is TiersLiteralExpr ? '下列档位' : _operand(arg));
    final example = tiers == null
        ? ''
        : '；${arg is ParamExpr ? '按默认档位' : '即'}：'
            '${_tieredPhrase(tiers, e.excessOnly, unit, _addUnit(arg))}';
    return '${_operand(e.value)} 按 $name 累进计算（$mode）$example';
  }

  Tiers? _tierValues(Expr e) {
    if (e is TiersLiteralExpr) return e.value;
    if (e is ParamExpr) {
      final v = package.parameters[e.key]?.defaultValue;
      if (v is Tiers) return v;
    }
    return null;
  }

  String _addUnit(Expr tierArg) {
    if (tierArg is ParamExpr) {
      final spec = package.parameters[tierArg.key]?.tierFields?['add'];
      if (spec?.type == 'money') return ' 元';
    }
    return '';
  }

  String _tieredPhrase(
      Tiers tiers, bool excessOnly, String unit, String addUnit) {
    if (tiers.tiers.isEmpty) return '没有任何档，结果为 0';
    final per = unit.isEmpty ? '单位' : unit;
    final parts = <String>[];
    for (final tier in tiers.tiers) {
      final add = tier.fields['add'];
      final addText = add is Rational ? add.toCanonicalString() : '（缺少 add）';
      final again = tier.index > 0 ? '再' : '';
      final from = '${tier.from.toCanonicalString()} $unit'.trimRight();
      final to = tier.to == null
          ? ''
          : '${tier.to!.toCanonicalString()} $unit'.trimRight();
      parts.add(excessOnly
          ? '超过 $from的部分${to.isEmpty ? '' : '（至 $to为止）'}每$per$again加 $addText$addUnit'
          : '达到 $from${to.isEmpty ? '' : '且不足 $to'}时全部数量每$per$again加 $addText$addUnit');
    }
    return parts.join('；');
  }

  String _unitOf(Expr e) {
    if (e is VarExpr) {
      final name = e.name;
      if (name.endsWith('hours') ||
          name.endsWith('Hours') ||
          name.contains('priorRegularHours')) {
        return '小时';
      }
      if (name.endsWith('minutes')) return '分钟';
      return '';
    }
    if (e is SumExpr) return _unitOf(e.value);
    if (e is RefExpr) return _unitOf(e.body);
    return '';
  }
}
