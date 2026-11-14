/// 官方规则文档（`docs/salary-rules/`）中由引擎自动生成的部分。
///
/// 文档中用成对的标记圈出生成区：
/// `<!-- generated:<名称> -->` …… `<!-- /generated:<名称> -->`，标记之间的内容每次重写。
/// 数据清单、参数类型、积木列表、枚举取值、资源上限与错误码取自引擎常量和源码；
/// 本文件只补充给人看的中文说明，任何一项在引擎中新增或删除而这里没有同步时直接报错，
/// 文档新鲜度测试（`test/rule_docs_test.dart`）因此失败。
library;

import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:salary_rules/src/compiler.dart';
import 'package:salary_rules/src/facts.dart';
import 'package:salary_rules/src/lines.dart';
import 'package:salary_rules/src/obligation_template.dart';
import 'package:salary_rules/src/obligations.dart';
import 'package:salary_rules/src/package.dart';
import 'package:salary_rules/src/params.dart';
import 'package:salary_rules/src/period_definition.dart';
import 'package:salary_rules/src/translate.dart';

/// 文档目录（相对仓库根）。`v1` 对应规则语言 1。
const String docsDir = 'docs/salary-rules';
const String docsVersionDir = 'docs/salary-rules/v$supportedLanguage';

/// 软件内「用 AI 制作规则」复制的文档副本（相对仓库根），内容与 [docsVersionDir] 逐字节相同。
const String assetDocsDir = 'app_flutter/assets/salary_rules_docs/v$supportedLanguage';

/// 作为完整范例嵌入文档的官方规则包（文件名不含扩展名 → 生成区名称）。
const Map<String, String> officialExamples = {
  'official.wenxiaoxing-parttime': 'example-wenxiaoxing-parttime',
  'official.ruixue': 'example-ruixue',
  'official.grade-hourly': 'example-grade-hourly',
};

final RegExp _marker = RegExp(
    r'<!-- generated:([a-z0-9-]+) -->\n[\s\S]*?<!-- /generated:\1 -->');

String _normalize(String text) => text.replaceAll('\r\n', '\n');

/// 把文档中的全部生成区替换为最新内容。文档中出现未知生成区、或某个生成区没有闭合时报错。
String applySections(String doc, Map<String, String> sections, String file) {
  final text = _normalize(doc);
  final opened = RegExp(r'<!-- generated:([a-z0-9-]+) -->')
      .allMatches(text)
      .map((m) => m.group(1)!)
      .toList();
  final closed = RegExp(r'<!-- /generated:([a-z0-9-]+) -->')
      .allMatches(text)
      .map((m) => m.group(1)!)
      .toList();
  if (opened.join(',') != closed.join(',')) {
    throw StateError('$file：生成区标记不成对（开 $opened，闭 $closed）');
  }
  for (final name in opened) {
    if (!sections.containsKey(name)) {
      throw StateError('$file：未知的生成区「$name」');
    }
  }
  return text.replaceAllMapped(_marker, (m) {
    final name = m.group(1)!;
    return '<!-- generated:$name -->\n${sections[name]!.trimRight()}\n<!-- /generated:$name -->';
  });
}

/// 按仓库当前内容计算文档与软件内副本应有的全文：相对仓库根的路径 → 内容。
Map<String, String> expectedDocFiles(String repoRoot) {
  final sections = generatedSections(repoRoot);
  final dir = Directory('$repoRoot/$docsVersionDir');
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.md'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final used = <String>{};
  final result = <String, String>{};
  for (final f in files) {
    final name = f.uri.pathSegments.last;
    final text = applySections(f.readAsStringSync(), sections, name);
    used.addAll(RegExp(r'<!-- generated:([a-z0-9-]+) -->')
        .allMatches(text)
        .map((m) => m.group(1)!));
    result['$docsVersionDir/$name'] = text;
    result['$assetDocsDir/$name'] = text;
  }
  final unused = sections.keys.toSet().difference(used);
  if (unused.isNotEmpty) {
    throw StateError('文档中缺少生成区：${unused.join('、')}');
  }
  return result;
}

/// 全部生成区：名称 → Markdown。
Map<String, String> generatedSections(String repoRoot) => {
      'engine-info': _engineInfo(),
      'data-list': _dataList(),
      'item-fields': _itemFields(),
      'param-types': _paramTypes(),
      'enums': _enums(),
      'block-list': _blockList(),
      'limits': _limits(),
      'error-codes': _errorCodes(repoRoot),
      for (final e in officialExamples.entries)
        e.value: _officialExample(repoRoot, e.key),
      'schema': _schema(repoRoot),
    };

String _code(String s) => '`$s`';

String _table(List<String> header, List<List<String>> rows) {
  String row(List<String> cells) =>
      '| ${cells.map((c) => c.replaceAll('|', r'\|').replaceAll('\n', ' ')).join(' | ')} |';
  return [
    row(header),
    '|${List.filled(header.length, '---').join('|')}|',
    for (final r in rows) row(r),
  ].join('\n');
}

String _engineInfo() => _table([
      '项目',
      '值'
    ], [
      ['规则语言版本（规则包 `language`）', '$supportedLanguage'],
      ['引擎', '$engineName@$engineVersion'],
      ['规则包格式（`format`）', '`ttm-salary-rule`'],
      ['文件扩展名', '`.ttmrule`（UTF-8 JSON）'],
    ]);

// ---------------------------------------------------------------- 数据清单

/// 每项框架数据的单位与取值（给人看的补充；键必须与引擎数据清单一致）。
const Map<String, String> _dataUnits = {
  'lesson.id': '文本',
  'lesson.type': '`regular` 正式课、`trial` 试听课、`conversion_reward` 转化奖励课',
  'lesson.noShow': '布尔（true 表示鸽子课）',
  'lesson.minutes': '整数分钟',
  'lesson.hours': '小时，等于 minutes ÷ 60 的精确值（90 分钟 = 1.5）',
  'lesson.date': '本地日期 `YYYY-MM-DD`，记课时冻结',
  'lesson.weekday': '1～7，1 为星期一，由本地日期推算',
  'lesson.startTime': '本地时间 `HH:mm`',
  'lesson.timezone': 'IANA 时区名，例如 `Asia/Shanghai`',
  'lesson.utc': 'UTC 时刻文本，例如 `2026-11-02T02:00:00Z`',
  'lesson.rewardHours': '小时；只有转化奖励课有值',
  'lesson.institutionId': '文本',
  'grade.key': '机构年级代号（文本），例如 `senior_1`',
  'grade.label': '年级名称（文本）',
  'student.id': '文本',
  'student.customHourlyRate': '元/小时；没有设置时为空（空不等于 0）',
  'student.priorRegularHours': '小时',
  'student.priorRegularHoursHere': '小时',
  'student.priorRegularHoursGroup': '小时（没有计薪组时等于在本机构的累计）',
  'trial.kind': '`new_sign` 新签、`expand` 扩科；未标记时为空',
  'trial.converted': '布尔；未标记时为空',
  'institution.id': '文本',
  'event.id': '文本',
  'event.type': '见下方「延迟权益事件」',
  'event.date': '本地日期',
  'obligation.id': '文本，`<权益模板 id>:<来源事件 id>`',
  'obligation.unit': '`hours` 或 `money`',
  'obligation.total': '权益总量（小时或元）',
  'obligation.remaining': '尚未兑现的数量',
  'obligation.createdDate': '本地日期',
  'obligation.triggerCount': '创建后已经出现过几次符合触发条件的事件',
  'obligation.redeemedCount': '已经兑现的期数',
  'period.key': '期间标识，例如 `2026-11`、`2026-Q4`、`W2026-11-02`、`C2026-10-26`、`R7:2026-11-15`',
  'period.start': '本地日期（含）',
  'period.end': '本地日期（不含）',
  'period.type': '期间类型，见下方「期间类型」',
  'period.timezone': 'IANA 时区名（创建期间时冻结）',
  'period.lessons': '集合：本期间、本机构的已完成课次（按课次 ID 排序）',
  'period.groupLessons': '集合：本期间、本计薪组的课次',
  'period.events': '集合：本期间的业务事件',
  'month.key': '月份 `YYYY-MM`；只在 `calendar_month` 时可用',
  'month.lessons': '集合，同 `period.lessons`；只在 `calendar_month` 的机构级规则中可用',
  'group.id': '文本',
  'normalAmount': '元；以「没有鸽子」运行该课型自己分支的金额（各明细先取整到分再相加）',
  'regularAmount': '元；以「没有鸽子」运行正式课分支的金额（兼容写法）',
};

String _yes(bool v) => v ? '✓' : '';

String _dataList() {
  final ordered = <String>[
    ...lessonDataVars,
    ...priorHourVars,
    'institution.id',
    ...eventVars,
    ...obligationStateVars,
    ...periodVars.where((v) => v != 'institution.id'),
    ...referenceAmountVars,
  ];
  final known = allKnownVars;
  if (ordered.toSet().length != known.length ||
      !ordered.toSet().containsAll(known)) {
    throw StateError('数据清单排序与引擎 allKnownVars 不一致');
  }
  final missing = known.difference(_dataUnits.keys.toSet());
  final extra = _dataUnits.keys.toSet().difference(known);
  if (missing.isNotEmpty || extra.isNotEmpty) {
    throw StateError('数据单位说明与引擎数据清单不一致：缺 $missing，多 $extra');
  }
  const month = PeriodDefinition(type: 'calendar_month', timezone: 'account_frozen');
  final periodInstitution = RulePackage.periodScope(month, 'institution').vars;
  final periodGroup = RulePackage.periodScope(month, 'group').vars;
  final rows = <List<String>>[];
  for (final v in ordered) {
    final session = sessionVars.contains(v) || referenceAmountVars.contains(v);
    rows.add([
      _code(v),
      dataLabels[v] ?? (throw StateError('translate.dart 的 dataLabels 缺少 $v')),
      _dataUnits[v]!,
      referenceAmountVars.contains(v) ? '仅鸽子课分支' : _yes(session),
      _yes(obligationCreateScope.vars.contains(v)),
      _yes(obligationTriggerScope.vars.contains(v)),
      _yes(periodInstitution.contains(v)),
      _yes(periodGroup.contains(v)),
    ]);
  }
  return [
    '用 `{"var": "<数据名>"}` 读取。表中「✓」表示该位置可以读取；在不可用的位置读取，加载时报 `E_VAR_NOT_AVAILABLE`，写了表中没有的名字报 `E_UNKNOWN_VAR`。',
    '',
    _table([
      '数据',
      '含义',
      '单位 / 取值',
      '单节课分支',
      '权益创建（when、value）',
      '权益触发（trigger.when、cancelWhen）',
      '期间（机构级）',
      '期间（计薪组级）',
    ], rows),
    '',
    '自定义字段用 `{"field": "<归属>.<字段key>"}` 读取，不用 `var`。各位置能读取的字段归属：',
    '',
    _table([
      '位置',
      '可读取的字段归属'
    ], [
      ['单节课分支、延迟权益', 'student、lesson、institution'],
      ['期间阶段（集合外）', 'institution、period'],
      ['期间集合项（`item.`）', 'student、lesson（写成 `{"field": "item.student.<key>"}`）'],
      ['规则说明 `explain` 的 `when`', '不能读取任何数据，只能读参数'],
    ]),
  ].join('\n');
}

String _itemFields() {
  final lessonRows = [
    for (final v in lessonDataVars)
      [_code('item.$v'), dataLabels[v]!, _dataUnits[v]!],
    ['`item.lines.<lineId>`', '服务器已确认的该课单节明细金额', '元；lineId 必须是本规则包单节课明细的 lineId'],
    ['`{"field": "item.student.<key>"}`、`{"field": "item.lesson.<key>"}`', '该课的学生 / 课次自定义字段', '按字段声明'],
  ];
  const eventLabels = {
    'id': '事件 ID',
    'type': '事件类型',
    'date': '事件本地日期',
    'studentId': '学生 ID',
    'obligationId': '相关权益 ID',
    'units': '数量',
  };
  if (!eventItemFields.every(eventLabels.containsKey) ||
      eventLabels.length != eventItemFields.length) {
    throw StateError('事件集合项字段说明与引擎 eventItemFields 不一致');
  }
  return [
    '集合汇总（`sum`、`count`、`group_sum`）的条件和取值里，用 `item.` 引用当前这一项。不同集合的项有不同字段：',
    '',
    '**课次集合**（`period.lessons`、`month.lessons`、`period.groupLessons`）的每一项：',
    '',
    _table(['写法', '含义', '单位 / 取值'], lessonRows),
    '',
    '**事件集合**（`period.events`）的每一项：',
    '',
    _table([
      '写法',
      '含义'
    ], [
      for (final f in eventItemFields) [_code('item.$f'), eventLabels[f]!]
    ]),
    '',
    '**`group_sum` 的结果**（可以再交给 `sum`、`count` 或 `allocate`）：`item.key`（分组键）、`item.value`（该组合计）。',
    '',
    '**`allocate` 的结果**（分段集合）：`item.key`、`item.quantity`（该段数量）、`item.from`、`item.to`、`item.rate`（该段单价）、`item.amount`（该段金额）、`item.band.index`（所在区间序号，从 0 起）、`item.band.from`、`item.band.to`、`item.band.<区间字段>`。',
    '`allocate` 第 2 个参数（排序单价）里可读 `item.key`、`item.value`；第 4 个参数（区间单价）里可读 `item.key`、`item.quantity`、`item.from`、`item.to`、`item.band.*`。',
  ].join('\n');
}

// ---------------------------------------------------------------- 参数类型

const Map<String, String> _typeForms = {
  'money': '金额（元）。数字输入框，可设 `min`、`max`、`scale`',
  'hours': '课时（小时）。数字输入框',
  'number': '普通数值（次数、系数等）。数字输入框',
  'percent': '百分比，写 0～100（50 表示 50%）。未写 `min`/`max` 时范围就是 0～100',
  'bool': '开关，取值 `true` / `false`',
  'enum': '下拉选项，必须写 `options`（互不相同的文本），取值是其中之一',
  'grade_columns': '年级表：每个机构年级一行，列由 `columns` 声明；年级本身由老师在机构里增删',
  'tiers': '档位表：`[{"from": 数, "to"?: 数, 字段...}]`，可增删档；用 `fields` 声明每档的字段',
  'text': '文本',
  'date': '本地日期 `YYYY-MM-DD`',
};

String _paramTypes() {
  for (final t in {...parameterTypes, ...columnTypes, ...scalarTypeLabels.keys}) {
    if (!_typeForms.containsKey(t)) throw StateError('参数类型「$t」缺少说明');
  }
  String scale(String t) =>
      defaultScales[t] == null ? '—' : '${defaultScales[t]} 位';
  return [
    '**参数 `parameters[*].type`**（老师在机构设置里填写，软件按声明生成表单）：',
    '',
    _table([
      '类型',
      '含义与表单',
      '默认最多小数位'
    ], [
      for (final t in parameterTypes) [_code(t), _typeForms[t]!, scale(t)]
    ]),
    '',
    '**年级表的列 `columns[*].type`、档位字段 `fields[*].type`**：${columnTypes.map(_code).join('、')}。',
    '',
    '**自定义字段 `customFields[*].type`**：${scalarTypeLabels.keys.map(_code).join('、')}；'
        '归属 `owner`：${FieldDecl.owners.map(_code).join('、')}。',
    '',
    '数值类型可以用 `scale` 改写小数位上限（0～10）。参数值、默认值、测试里的参数值超过小数位时报 `E_PARAM_PRECISION`，超出 `min`/`max` 报 `E_PARAM_RANGE`。',
  ].join('\n');
}

// ---------------------------------------------------------------- 枚举

const Map<String, String> _periodTypeLabels = {
  'calendar_week': '自然周；`weekStart` 可选，默认 `monday`',
  'calendar_month': '自然月（别名 `monthly`）',
  'calendar_quarter': '自然季度（1–3、4–6、7–9、10–12 月）',
  'fixed_cycle': '每月固定日开账；必须写 `startDay`（1～31），当月没有这一天时取该月最后一天',
  'rolling_days': '滚动天数；必须写 `days`（1～366），给定日期是窗口最后一天',
};

const Map<String, String> _settlementLabels = {
  'realtime': '实时计算，随期间内课次变化，不能结算锁定',
  'lock_on_settle': '老师发起结算时由服务器复算后锁定，之后不可变',
  'lock_on_period_end': '期间结束、过了 `closeDelayDays` 宽限天数后由服务器锁定（别名 `lock_on_month_end`，只能用在 `monthly` 简写）',
};

const Map<String, String> _kindLabels = {
  'base': '普通明细（默认），金额不得为负',
  'adjustment': '调整，允许为负，必须写 `reason`',
  'deduction': '扣款，允许为负，必须写 `reason`',
  'reversal': '冲销，允许为负，必须写 `reason`',
};

const Map<String, String> _modeLabels = {
  'add': '在按课计薪之外另加（默认）',
  'replace': '替代被替代的单节明细（必须配合 `replaces`）',
};

const Map<String, String> _eventLabels = {
  'trial_converted': '试听转化（可创建权益）',
  'lesson_completed': '完成一节课（可创建权益，也是唯一的触发事件）',
  'source_deleted': '来源事件被删除（按 `onSourceDeleted` 处理）',
  'student_moved': '学生换机构（按 `onStudentMoved` 处理）',
  'rule_upgrade': '规则升级（按 `onRuleUpgrade` 处理）',
};

const Map<String, String> _policyLabels = {
  'onSourceDeleted': '来源事件（例如试听）被删除时',
  'onStudentMoved': '学生换到其他机构时',
  'onRuleUpgrade': '机构规则升级时',
  'onExpired': '过了期限时',
  'onSettled': '已兑现的部分已经结算、来源又被删除时',
};

const Map<String, String> _redemptionSettlementLabels = {
  'per_lesson': '兑现金额像单节课一样由老师单独结算，结算后不可变',
  'with_period': '不单独结算，随兑现课所在期间锁定或结算（默认，不写即为此值）',
};

String _enums() {
  void same(Iterable<String> engine, Map<String, String> labels, String what) {
    if (engine.toSet().length != labels.length ||
        !labels.keys.toSet().containsAll(engine)) {
      throw StateError('$what 的说明与引擎不一致');
    }
  }

  same(periodTypes, _periodTypeLabels, '期间类型');
  same(settlementModes, _settlementLabels, '结算方式');
  same(lineKinds, _kindLabels, '明细类型');
  same(lineModes, _modeLabels, '期间明细 mode');
  same(obligationEventTypes, _eventLabels, '权益事件');
  same(obligationPolicies.keys, _policyLabels, '权益生命周期');
  same(redemptionSettlements, _redemptionSettlementLabels, '兑现金额结算');
  return [
    _table([
      '项目',
      '可选值'
    ], [
      ['单节课分支 `session.*`', sessionBranchLabels.entries.map((e) => '`${e.key}` ${e.value}').join('；')],
      ['课型 `lesson.type`', lessonTypes.map(_code).join('、')],
      ['试听类型 `trial.kind`', trialKinds.map(_code).join('、')],
      ['期间类型 `periodDefinition.type`', periodTypes.map((t) => '`$t` ${_periodTypeLabels[t]}').join('；')],
      ['周起始 `weekStart`', weekdayNames.map(_code).join('、')],
      ['期间时区 `periodDefinition.timezone`', '`account_frozen`（使用期间创建时冻结的账号时区，推荐）或具体 IANA 时区名'],
      ['宽限天数 `closeDelayDays`', '0～31 的整数'],
      ['期间明细结算 `settlement`', settlementModes.map((t) => '`$t` ${_settlementLabels[t]}').join('；')],
      ['明细类型 `kind`', lineKinds.map((t) => '`$t` ${_kindLabels[t]}').join('；')],
      ['期间明细 `mode`', lineModes.map((t) => '`$t` ${_modeLabels[t]}').join('；')],
      ['规则作用域 `scope`', '`institution` 机构级（默认，读 `period.lessons`）；`group` 计薪组级（读 `period.groupLessons`）'],
      ['权益创建事件 `on`', obligationCreateEvents.map(_code).join('、')],
      ['权益触发事件 `trigger.event`', obligationTriggerEvents.map(_code).join('、')],
      ['权益单位 `unit`', '`hours`（按 `redeemAs` 分支计价）、`money`（兑现数量就是金额，元）'],
      ['权益计价 `pricingVersion`', '`origin` 按创建时的规则和学生资料；`current` 按兑现时的规则和学生资料'],
      ['权益期限 `expiry`', '`"never"` 或 `{"afterDays": 1～3660}`'],
      for (final e in obligationPolicies.entries)
        ['权益 `${e.key}`（${_policyLabels[e.key]}）', e.value.map(_code).join('、')],
      [
        '兑现金额结算 `settlement`（可选）',
        redemptionSettlements
            .map((s) => '`$s` ${_redemptionSettlementLabels[s]}')
            .join('；'),
      ],
      ['权益事件 `events[*].type`', obligationEventTypes.map((t) => '`$t` ${_eventLabels[t]}').join('；')],
      ['权益状态 `status`', obligationStatuses.map(_code).join('、')],
      ['导入渠道（软件记录，不写进规则包）', packageChannels.entries.map((e) => '`${e.key}` ${e.value}').join('；')],
      ['把关模式', gateModes.entries.map((e) => '`${e.key}` ${e.value}').join('；')],
    ]),
  ].join('\n');
}

// ---------------------------------------------------------------- 积木

/// 积木的写法与含义（键必须与引擎白名单 ruleOps 完全一致）。
const Map<String, (String, String)> _blocks = {
  'var': ('{"var": "数据名"}', '读取框架数据（见「全部数据」）；可能为空值'),
  'param': ('{"param": "参数key"}', '读取老师填写的参数；未填写且没有默认值时报 E_PARAM_MISSING'),
  'field': ('{"field": "归属.字段key"}', '读取规则包声明的自定义字段；集合项内写 item.student.key'),
  'ref': ('{"ref": "定义名"}', '引用 definitions 中的公共表达式；不能循环引用'),
  '+': ('{"+": [a, b, ...]}', '相加，至少 2 个参数'),
  '-': ('{"-": [a, b]} 或 {"-": [a]}', '相减；只有 1 个参数时取负'),
  '*': ('{"*": [a, b, ...]}', '相乘，至少 2 个参数'),
  '/': ('{"/": [a, b]}', '相除；除数为 0 报 E_DIV_ZERO'),
  'min': ('{"min": [a, ...]}', '取最小值'),
  'max': ('{"max": [a, ...]}', '取最大值'),
  'round_money': ('{"round_money": a}', '在中间步骤显式四舍五入（远离零）到分'),
  '==': ('{"==": [a, b]}', '相等；两边类型必须相同，任一边为空值即报错'),
  '!=': ('{"!=": [a, b]}', '不相等；规则同 =='),
  '>': ('{">": [a, b]}', '大于；只比较两个数值、两个日期或两个时间'),
  '>=': ('{">=": [a, b]}', '大于等于'),
  '<': ('{"<": [a, b]}', '小于'),
  '<=': ('{"<=": [a, b]}', '小于等于'),
  'and': ('{"and": [c1, c2, ...]}', '并且；按顺序短路，条件必须是布尔值'),
  'or': ('{"or": [c1, c2, ...]}', '或者；按顺序短路'),
  'not': ('{"not": c}', '取反'),
  'is_empty': ('{"is_empty": x}', '空值、空文本、空集合为 true；0 和 false 不是空'),
  'if': ('{"if": [条件1, 结果1, 条件2, 结果2, ..., 否则]}', '多分支条件；必须有「否则」，只计算选中的分支'),
  'case': ('{"case": [对象, 值1, 结果1, ..., 默认?]}', '按值匹配；匹配值必须是字面量且不重复；没有匹配又没有默认时报 E_NO_BRANCH'),
  'lookup': ('{"lookup": ["年级表参数key", 年级代号, "列key"]}', '查年级表；没有该年级或单元格没填报 E_LOOKUP_MISSING'),
  'tier_pick': ('{"tier_pick": [数值, 档位, "字段"?]}', '落在哪一档取哪一档的字段（默认 value）；区间连续：第 i 档到下一档 from 为止'),
  'tiered': ('{"tiered": [数值, 档位, "excess_only" 或 "all"]}', '累进，各档叠加，读每档 add：excess_only 只计该档区间内的数量，all 落入该档时按全部数量计'),
  'segmented': ('{"segmented": [起点, 长度, 基础单价, 档位]}', '区间 [起点, 起点+长度) 跨过门槛时拆段，每段单价 = 基础单价 + 段起点已生效各档 add 之和'),
  'sum': ('{"sum": [集合, 条件, 取值]}', '对集合中满足条件的项求和；条件、取值里用 item.'),
  'count': ('{"count": [集合, 条件]}', '数满足条件的项'),
  'group_sum': ('{"group_sum": [集合, 分组键, 条件, 取值]}', '按键分组求和，结果是集合（item.key、item.value），按键排序'),
  'allocate': ('{"allocate": [group_sum结果, 排序单价, 区间表, 区间单价]}', '把各组数量按单价从低到高依次填进区间表（从 0 起连续覆盖），返回分段集合，再用 sum 求和'),
};

String _blockList() {
  final missing = ruleOps.difference(_blocks.keys.toSet());
  final extra = _blocks.keys.toSet().difference(ruleOps);
  if (missing.isNotEmpty || extra.isNotEmpty) {
    throw StateError('积木说明与引擎白名单不一致：缺 $missing，多 $extra');
  }
  return [
    '规则语言 $supportedLanguage 只有下面 ${ruleOps.length} 种积木（白名单）。每个运算写成只有一个键的对象 `{"运算名": [参数...]}`，只有一个参数时可以省略数组。出现其他运算名，整个规则包加载失败（`E_UNKNOWN_OP`）。',
    '',
    _table([
      '积木',
      '写法',
      '含义'
    ], [
      for (final op in ruleOps)
        [_code(op), '`${_blocks[op]!.$1}`', _blocks[op]!.$2]
    ]),
  ].join('\n');
}

// ---------------------------------------------------------------- 上限

String _limits() {
  const l = EngineLimits();
  return _table([
    '项目',
    '上限',
    '超出时'
  ], [
    ['规则包大小', '${l.maxPackageBytes ~/ 1024} KB（UTF-8）', '`E_LIMIT_SIZE`'],
    ['表达式节点', '${l.maxNodes} 个（定义只计一次）', '`E_LIMIT_NODES`'],
    ['嵌套层数', '${l.maxDepth} 层（含 ref 展开）', '`E_LIMIT_DEPTH`'],
    ['档位', '${l.maxTiers} 档', '`E_LIMIT_TIERS`'],
    ['年级表', '${l.maxGradeRows} 行', '`E_LIMIT_GRADE_ROWS`'],
    ['自定义字段', '${l.maxCustomFields} 个', '`E_LIMIT_FIELDS`'],
    ['测试样例', '${l.maxTests} 条', '`E_LIMIT_TESTS`'],
    ['单次计算步数', '${l.stepBudget} 步（每个节点 1 步，集合每项再加 1 步）', '`E_STEP_BUDGET`'],
    ['测试夹具展开', '${l.maxFixtureLessons} 节课', '`E_LIMIT_FIXTURE`'],
    ['中间结果', '绝对值小于 10^15', '`E_OVERFLOW`'],
    ['单条明细', '绝对值小于 10^13 元', '`E_OVERFLOW`'],
    ['JSON 数字', '绝对值小于 10^15，最多 18 位小数，不能用指数写法', '`E_NUMBER_RANGE` / `E_NUMBER_FORMAT`'],
  ]);
}

// ---------------------------------------------------------------- 错误码

/// 错误码 → （出现在哪里，含义与改法）。键必须与引擎源码中出现的错误码完全一致。
const Map<String, (String, String)> _errors = {
  'E_JSON': ('第一道', 'JSON 写法错误（缺逗号、引号、括号等）。按报错的行列号修正，只输出纯 JSON'),
  'E_JSON_DUPLICATE_KEY': ('第一道', '同一个对象里出现了重复的键。删除或合并重复的键'),
  'E_JSON_DANGEROUS_KEY': ('第一道', '使用了 `__proto__`、`constructor`、`prototype` 作为键名。改用其他名字'),
  'E_JSON_UNICODE': ('第一道', '文本里有非法的 Unicode（不成对的代理项）。删除该字符'),
  'E_NUMBER_FORMAT': ('第一道', '数字写法不允许：指数（1e5）、NaN、Infinity、正号、前导零、`1.` 这类写法。写成普通十进制，例如 100000、0.5'),
  'E_NUMBER_RANGE': ('第一道', '数字太大（绝对值 ≥ 10^15）或小数超过 18 位'),
  'E_SCHEMA': ('第一道', '规则包结构不符合格式：缺少必填字段、多了不认识的字段、取值不在可选范围、id/版本号格式不对、`mode`/`settlement`/`reason` 等写法问题。按报错位置对照第二章和 JSON Schema 修改'),
  'E_LANGUAGE': ('第一道', '`language` 高于本软件支持的规则语言版本。写 `"language": 1`；如果确实需要新版本语言，请更新软件'),
  'E_IDENTITY': ('第一道（后台）', '官方规则包的 id 必须以 `official.` 开头且 `source` 为 `official`。老师自制的规则包不会遇到'),
  'E_IMPERSONATION': ('第一道', '非官方渠道的规则包自称官方（id 以 `official` 开头或 `source` 为 `official`）。把 `source` 改为 `user`，id 写成 `user.draft` 之类'),
  'E_SIGNATURE': ('第一道（官方目录）', '官方规则包签名未通过。老师自制的规则包不会遇到'),
  'E_LIMIT_SIZE': ('第一道', '规则包超过大小上限。删除重复内容，把重复的表达式放进 definitions'),
  'E_LIMIT_NODES': ('第一道', '表达式节点太多。用 definitions + ref 复用公共部分'),
  'E_LIMIT_DEPTH': ('第一道', '表达式嵌套太深。拆成几个 definitions'),
  'E_LIMIT_TIERS': ('第一道 / 计算', '档位超过上限'),
  'E_LIMIT_GRADE_ROWS': ('第一道 / 计算', '年级表行数超过上限'),
  'E_LIMIT_FIELDS': ('第一道', '自定义字段超过上限'),
  'E_FIELD_OWNER_CONFLICT': ('第一道', '同一个自定义字段 key 声明给了两种归属。字段 ID 不含归属，一个 key 只能属于 student、lesson、institution、period 中的一种'),
  'E_LIMIT_TESTS': ('第一道', '测试样例超过上限'),
  'E_LIMIT_FIXTURE': ('测试', '夹具展开的课次超过上限'),
  'E_SYNTAX': ('第一道', '表达式写法错误：一个运算对象有多个键、直接写了 null、数组单独作为表达式、case 匹配值不是字面量或重复、tiered 方式写错等'),
  'E_ARITY': ('第一道', '积木的参数个数不对。对照积木表的写法'),
  'E_UNKNOWN_OP': ('第一道', '使用了白名单以外的运算。只能用积木表中的运算，不要自创'),
  'E_UNKNOWN_VAR': ('第一道', '读取了数据清单中没有的数据，或集合项没有该字段。只能用数据清单中的名字'),
  'E_VAR_NOT_AVAILABLE': ('第一道', '数据存在，但不能在这个位置读取（例如在单节课里读 `period.lessons`，在期间阶段读 `lesson.hours`）。对照数据清单的「可用位置」'),
  'E_SCOPE': ('第一道 / 计算', '`item.` 只能在集合汇总的条件或取值里使用'),
  'E_UNKNOWN_PARAM': ('第一道', '用了没有在 `parameters` 中声明的参数，或 explain 占位符不是参数键'),
  'E_UNKNOWN_COLUMN': ('第一道', 'lookup 的列名不在该年级表的 `columns` 中'),
  'E_UNKNOWN_FIELD': ('第一道 / 计算', '用了没有在 `customFields` 中声明的自定义字段，或字段路径写错'),
  'E_UNKNOWN_REF': ('第一道', '`ref` 引用的定义不存在'),
  'E_UNKNOWN_LINE': ('第一道', '`item.lines.<lineId>` 或替代声明引用了不存在的单节课 lineId'),
  'E_CYCLE': ('第一道', 'definitions 之间循环引用。改成单向引用'),
  'E_RECURSION': ('第一道', '在鸽子课分支以外读取了 `normalAmount` / `regularAmount`。这两个只能在 `session.noShow` 中使用'),
  'E_DUPLICATE_LINE': ('第一道', '两条明细用了同一个 lineId。每条明细的 lineId 在规则包内必须唯一'),
  'E_OBLIGATION_POLICY': ('第一道', '延迟权益缺少必须声明的项：`maxPerEvent`、`expiry`，或五项生命周期处理之一'),
  'E_TESTS_MISSING': ('第一道', '没有 `tests`。每个规则包都必须写测试样例'),
  'E_TESTS_STAGE': ('第一道', '某个计算阶段没有对应的测试（单节课要有 session/sessions 测试，期间要有 period/month 测试，权益要有 obligations 测试）'),
  'E_TEST': ('第二道', '测试样例本身写法错误：必须恰好包含一个阶段键，并二选一写 `expect` 或 `expectError`'),
  'E_TEST_FAILED': ('第二道', '测试样例算出的金额与预期不符（「预期 X，实际 Y」）。先确认规则描述，再改规则或改预期；不要为了通过而改预期'),
  'E_COVERAGE': ('第二道', '测试覆盖不足：缺少某个分支、档位边界（低于 / 等于 / 高于）、空值、期间边界、权益创建 / 兑现 / 部分兑现 / 到期或同一时刻课次的测试。按提示补测试'),
  'E_FIXTURE': ('测试', '`@fixture:<名称>` 引用的夹具不存在或写法错误'),
  'E_SEMANTIC': ('平台语义测试（投稿 / 官方）', '平台语义测试集发现规则缺陷，例如鸽子课比正常上课还多、课时越长钱越少、替代按课计薪后重复发放'),
  'E_SEMANTIC_PARAMS': ('平台语义测试（投稿 / 官方）', '投稿或官方规则包缺少顶层 `semanticParams`'),
  'E_SEMANTIC_COVERAGE': ('平台语义测试（投稿 / 官方）', '`semanticParams` 不完整，超过 20% 的场景被跳过。补全年级表的每一列、档位和比例'),
  'E_VERSION_ID': ('版本规则', '新版本与上一版本的 id 不同'),
  'E_VERSION_NOT_NEWER': ('版本规则', '内容变了但版本号没有升高'),
  'E_VERSION_BUMP': ('版本规则', '改了金额算法却只升了修订号。改金额算法要升主版本或次版本'),
  'E_VERSION_PREVIOUS': ('版本规则', '提供的上一版本无法加载'),
  'E_PARAM_MISSING': ('计算', '参数没有填写，也没有默认值。给参数写 `default`，或在测试 `params` 中给出'),
  'E_PARAM_TYPE': ('第一道 / 计算', '参数值类型不对（例如百分比写成文本、选项不在 options 中、年级表多了未声明的列）'),
  'E_PARAM_PRECISION': ('第一道 / 计算', '参数值小数位超过声明精度（金额 2 位、课时 4 位、百分比 4 位、数值 6 位，可用 scale 改）'),
  'E_PARAM_RANGE': ('第一道 / 计算', '参数值超出 `min` / `max`'),
  'E_PARAM_UNKNOWN': ('计算', '给出了规则包没有声明的参数'),
  'E_NULL': ('计算', '空值参与了运算或比较（空值不等于 0）。先用 `is_empty` 判断，例如学生没有自定义时薪时改用年级时薪'),
  'E_TYPE': ('第一道 / 计算', '类型不匹配：数字与文本比较、条件不是布尔值、在需要集合的地方给了数值等'),
  'E_DIV_ZERO': ('计算', '除数为 0。先判断除数是否为 0，例如总课时为 0 时比例按 0 处理'),
  'E_OVERFLOW': ('计算', '金额或中间结果超出允许范围'),
  'E_RANGE': ('计算', 'segmented 长度为负，或 allocate 分组数量为负'),
  'E_LOOKUP_MISSING': ('计算', '年级表中没有该年级，或该年级这一列没有填写。测试里的年级必须在参数（默认值或测试 params）中填全'),
  'E_TIER': ('第一道 / 计算', '档位写错：缺少 from、from 没有严格递增、to 不大于 from 或与下一档重叠、缺少该积木要读的字段（tiered/segmented 读 add，tier_pick 读 value 或指定字段）'),
  'E_TIER_NO_MATCH': ('计算', 'tier_pick 的数值不在任何档位内。第一档 from 写到最小可能值（通常是 0）'),
  'E_ALLOCATE_UNCOVERED': ('计算', 'allocate 的区间表没有从 0 起连续覆盖全部数量。最后一档不要写 to'),
  'E_NO_BRANCH': ('计算', '这节课的课型没有对应的单节课分支，或 case 没有匹配又没有默认值。声明该分支（例如 trial），或给 case 加默认值'),
  'E_NO_STAGE': ('计算', '对没有期间阶段的规则包做期间计算'),
  'E_NEGATIVE': ('计算', '普通明细（kind 为 base）算出负数，或权益值为负。检查公式；确实要扣钱时用 `kind: "deduction"` 并写 `reason`'),
  'E_STEP_BUDGET': ('计算', '计算步数超过上限。减少嵌套的集合汇总'),
  'E_DATE': ('计算', '日期、时间或时区写法错误，或期间计算的课次缺少 date'),
  'E_PERIOD': ('计算', '期间键格式不对、与期间边界不对齐，或 key 与 date 同时给出 / 都没给'),
  'E_TIMEZONE': ('计算', '规则写死的时区与课次 / 期间时区不一致。一般写 `account_frozen`'),
  'E_INPUT': ('计算', '计算输入（测试样例里的课次、事件等）写法错误：课型不支持、缺 id、minutes 与 hours 不一致、计价键重复等'),
  'E_OBLIGATION_SNAPSHOT': ('计算', '按创建时计价（origin）的权益缺少创建时的学生资料快照。由软件处理，规则包不会遇到'),
  'E_OBLIGATION_TEMPLATE': ('计算', '已有权益的模板不在本规则修订中。由软件处理'),
  'E_REQUEST': ('软件调用', '调用引擎的请求写法错误。规则包作者不会遇到'),
  'E_INTERNAL': ('软件', '引擎内部错误。请把规则包和报错反馈给软件作者'),
};

/// 引擎源码中出现的全部错误码。
Set<String> engineErrorCodes(String repoRoot) {
  final codes = <String>{};
  final pattern = RegExp(r"'(E_[A-Z_]+)'");
  for (final f in Directory('$repoRoot/packages/salary_rules/lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))) {
    for (final m in pattern.allMatches(f.readAsStringSync())) {
      codes.add(m.group(1)!);
    }
  }
  return codes;
}

String _errorCodes(String repoRoot) {
  final codes = engineErrorCodes(repoRoot);
  final missing = codes.difference(_errors.keys.toSet());
  final extra = _errors.keys.toSet().difference(codes);
  if (missing.isNotEmpty || extra.isNotEmpty) {
    throw StateError('错误码说明与引擎源码不一致：缺 $missing，多 $extra');
  }
  final sorted = codes.toList()..sort();
  return _table([
    '错误码',
    '出现在',
    '含义与改法'
  ], [
    for (final c in sorted) [_code(c), _errors[c]!.$1, _errors[c]!.$2]
  ]);
}

// ---------------------------------------------------------------- 完整范例与 Schema

String _officialExample(String repoRoot, String id) {
  final text = _normalize(
          File('$repoRoot/rule-packs/official/$id.ttmrule').readAsStringSync())
      .trimRight();
  final package = RulePackage.load(text);
  final description = package.value['description'] as String? ?? '';
  return [
    '- 规则包：`${package.id}`，版本 ${package.version}，测试样例 ${package.tests.length} 条。',
    '- 中文规则描述（规则包 `description` 原文）：$description',
    '',
    '```json ttmrule-official',
    text,
    '```',
  ].join('\n');
}

String _schema(String repoRoot) {
  final text = _normalize(
          File('$repoRoot/rule-packs/schema/ttmrule.schema.json').readAsStringSync())
      .trimRight();
  return ['```json schema', text, '```'].join('\n');
}
