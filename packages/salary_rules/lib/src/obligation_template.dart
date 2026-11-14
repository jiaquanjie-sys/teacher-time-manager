import 'compiler.dart';
import 'errors.dart';
import 'json_access.dart';
import 'rational.dart';

const Set<String> obligationCreateEvents = {
  'trial_converted',
  'lesson_completed'
};
const Set<String> obligationTriggerEvents = {'lesson_completed'};

/// 生命周期处理方式的可选值；每项都必须在规则中显式声明（方案 5.3）。
const Map<String, Set<String>> obligationPolicies = {
  'onSourceDeleted': {'cancel', 'keep'},
  'onStudentMoved': {'cancel', 'keep'},
  'onRuleUpgrade': {'keep', 'cancel'},
  'onExpired': {'forfeit'},
  'onSettled': {'keep', 'reverse'},
};

/// 兑现金额（账本中的权益兑现明细）怎样结算：`per_lesson` 像单节课一样由老师单独结算；
/// `with_period` 不单独结算，只随所在期间锁定或结算。不写时为 `with_period`（引入本字段前的行为）。
const Set<String> redemptionSettlements = {'per_lesson', 'with_period'};
const String defaultRedemptionSettlement = 'with_period';

const VarScope obligationCreateScope = VarScope(
  '延迟权益创建',
  {...lessonDataVars, 'institution.id', ...eventVars},
  fieldOwners: {'student', 'lesson', 'institution'},
);

const VarScope obligationTriggerScope = VarScope(
  '延迟权益触发',
  {...lessonDataVars, 'institution.id', ...eventVars, ...obligationStateVars},
  fieldOwners: {'student', 'lesson', 'institution'},
);

/// 通用延迟权益模板（`obligations` 的一项，或由 `conversionReward` 编译而来）。
class ObligationTemplate {
  ObligationTemplate({
    required this.id,
    required this.on,
    required this.value,
    required this.unit,
    required this.immediate,
    required this.nth,
    required this.installments,
    required this.maxPerEvent,
    required this.redeemAs,
    required this.pricingVersion,
    required this.expiryDays,
    required this.policies,
    required this.path,
    this.settlement = defaultRedemptionSettlement,
    this.when,
    this.triggerEvent,
    this.triggerWhen,
    this.cancelWhen,
  });

  final String id;
  final String on;
  final CompiledExpr? when;
  final CompiledExpr value;
  final String unit;
  final bool immediate;
  final String? triggerEvent;
  final CompiledExpr? triggerWhen;

  /// 创建后第 [nth] 次符合条件的事件开始兑现，之后每次符合条件的事件兑现一期。
  final int nth;
  final int installments;

  /// 一次事件最多兑现本模板的几项权益。
  final int maxPerEvent;
  final String redeemAs;
  final String pricingVersion;

  /// null 表示永不过期；否则自创建日起第 N 天（含）开始视为过期。
  final int? expiryDays;
  final CompiledExpr? cancelWhen;
  final Map<String, String> policies;
  final String path;

  /// 兑现明细的结算方式，见 [redemptionSettlements]。
  final String settlement;

  static const Set<String> keys = {
    'id', 'on', 'when', 'value', 'unit', 'trigger', 'installments',
    'maxPerEvent', //
    'redeemAs', 'pricingVersion', 'expiry', 'cancelWhen', 'description',
    'onSourceDeleted', 'onStudentMoved', 'onRuleUpgrade', 'onExpired',
    'onSettled', 'settlement',
  };

  /// [keyPaths] 用于兼容简写：把编译后结构的字段映射回原始规则包中的位置。
  static ObligationTemplate parse(Map<String, Object?> map, String path,
      Compiler compiler, Set<String> sessionBranches,
      {Map<String, String> keyPaths = const {}}) {
    const what = '延迟权益声明';
    String at(String key) => keyPaths[key] ?? pointer(path, key);
    checkKeys(map, keys, path, what);
    final id = requireIdentifier(map, 'id', path, what);
    final on = requireString(map, 'on', path, what);
    if (!obligationCreateEvents.contains(on)) {
      throw RuleError(
          'E_SCHEMA', '权益「$id」的 on 必须是 ${obligationCreateEvents.join('、')} 之一',
          path: at('on'));
    }
    final unit = requireString(map, 'unit', path, what);
    if (unit != 'hours' && unit != 'money') {
      throw RuleError('E_SCHEMA', '权益「$id」的 unit 必须是 hours 或 money',
          path: at('unit'));
    }
    if (!map.containsKey('value')) {
      throw RuleError('E_SCHEMA', '权益「$id」缺少 value（权益值）', path: path);
    }

    final trigger = map['trigger'];
    var immediate = false;
    String? triggerEvent;
    CompiledExpr? triggerWhen;
    var nth = 1;
    if (trigger == 'immediate') {
      immediate = true;
    } else if (trigger is Map<String, Object?>) {
      final tPath = at('trigger');
      checkKeys(trigger, const {'event', 'when', 'nth'}, tPath, '触发条件');
      triggerEvent = requireString(trigger, 'event', tPath, '触发条件');
      if (!obligationTriggerEvents.contains(triggerEvent)) {
        throw RuleError(
            'E_SCHEMA', '触发事件只能是 ${obligationTriggerEvents.join('、')}',
            path: pointer(tPath, 'event'));
      }
      nth = optionalInt(trigger, 'nth', tPath, '触发条件', min: 1, max: 1000) ?? 1;
      if (trigger.containsKey('when')) {
        triggerWhen = compiler.compile(trigger['when'], pointer(tPath, 'when'));
      }
    } else {
      throw RuleError('E_SCHEMA',
          '权益「$id」必须声明 trigger：immediate 或 {"event": ..., "when": ..., "nth": N}',
          path: at('trigger'));
    }

    final installments =
        optionalInt(map, 'installments', path, what, min: 1, max: 1000) ?? 1;
    if (immediate && installments != 1) {
      throw RuleError('E_SCHEMA', '立即兑现（immediate）的权益只能一次兑现，installments 必须为 1',
          path: at('installments'));
    }
    final maxPerEvent =
        optionalInt(map, 'maxPerEvent', path, what, min: 1, max: 1000);
    if (!immediate && maxPerEvent == null) {
      throw RuleError(
          'E_OBLIGATION_POLICY', '权益「$id」必须声明 maxPerEvent（一次事件最多兑现几项）',
          path: path);
    }
    final redeemAs = requireString(map, 'redeemAs', path, what);
    if (!sessionBranches.contains(redeemAs)) {
      throw RuleError(
          'E_SCHEMA', '权益「$id」的 redeemAs「$redeemAs」不是已声明的 session 分支',
          path: at('redeemAs'));
    }
    final pricingVersion = requireString(map, 'pricingVersion', path, what);
    if (pricingVersion != 'origin' && pricingVersion != 'current') {
      throw RuleError(
          'E_SCHEMA', 'pricingVersion 必须是 origin（按创建时规则）或 current（按兑现时规则）',
          path: at('pricingVersion'));
    }
    final expiry = map['expiry'];
    int? expiryDays;
    if (expiry is Map<String, Object?>) {
      checkKeys(expiry, const {'afterDays'}, at('expiry'), 'expiry');
      expiryDays = optionalInt(expiry, 'afterDays', at('expiry'), 'expiry',
          min: 1, max: 3660);
      if (expiryDays == null) {
        throw RuleError('E_SCHEMA', 'expiry 需要 afterDays', path: at('expiry'));
      }
    } else if (expiry != 'never') {
      throw RuleError(
          'E_OBLIGATION_POLICY', '权益「$id」必须声明 expiry：never 或 {"afterDays": N}',
          path: at('expiry'));
    }
    final policies = <String, String>{};
    for (final entry in obligationPolicies.entries) {
      final value = map[entry.key];
      if (value is! String || !entry.value.contains(value)) {
        throw RuleError(
            'E_OBLIGATION_POLICY',
            '权益「$id」必须声明 ${entry.key}（可选：${entry.value.join('、')}）；'
                '删除来源、学生换机构、规则升级、到期和已结算后的处理都不能留给框架猜测',
            path: at(entry.key));
      }
      policies[entry.key] = value;
    }
    final settlement = map['settlement'] ?? defaultRedemptionSettlement;
    if (settlement is! String || !redemptionSettlements.contains(settlement)) {
      throw RuleError(
          'E_SCHEMA',
          '权益「$id」的 settlement 只能是 per_lesson（兑现金额像单节课一样由老师单独结算）'
              '或 with_period（不单独结算，随所在期间锁定或结算）；不写时为 with_period',
          path: at('settlement'));
    }
    final template = ObligationTemplate(
      id: id,
      on: on,
      when: map.containsKey('when')
          ? compiler.compile(map['when'], at('when'))
          : null,
      value: compiler.compile(map['value'], at('value')),
      unit: unit,
      immediate: immediate,
      triggerEvent: triggerEvent,
      triggerWhen: triggerWhen,
      nth: nth,
      installments: installments,
      maxPerEvent: maxPerEvent ?? 1,
      redeemAs: redeemAs,
      pricingVersion: pricingVersion,
      expiryDays: expiryDays,
      cancelWhen: map.containsKey('cancelWhen')
          ? compiler.compile(map['cancelWhen'], at('cancelWhen'))
          : null,
      policies: policies,
      path: path,
      settlement: settlement,
    );
    if (template.when != null)
      obligationCreateScope.validate(template.when!.reqs);
    obligationCreateScope.validate(template.value.reqs);
    if (triggerWhen != null) obligationTriggerScope.validate(triggerWhen.reqs);
    if (template.cancelWhen != null)
      obligationTriggerScope.validate(template.cancelWhen!.reqs);
    return template;
  }

  /// `conversionReward` 兼容简写 → 通用权益结构。未写的生命周期处理取下列默认值
  /// （与现行转化奖励行为一致，见工作记录「待确认问题」）。
  static Map<String, Object?> fromConversionReward(
      Map<String, Object?> raw, String path) {
    const what = 'conversionReward';
    checkKeys(
        raw,
        const {
          'timing', 'pricingVersion', 'hours', 'when', 'expiry',
          'maxPerEvent', //
          'onSourceDeleted', 'onStudentMoved', 'onRuleUpgrade', 'onExpired',
          'onSettled', 'settlement',
        },
        path,
        what);
    final timing = requireString(raw, 'timing', path, what);
    if (timing != 'next_regular' && timing != 'immediate') {
      throw RuleError(
          'E_SCHEMA', 'conversionReward.timing 必须是 next_regular 或 immediate',
          path: pointer(path, 'timing'));
    }
    if (!raw.containsKey('hours')) {
      throw RuleError('E_SCHEMA', 'conversionReward 缺少 hours', path: path);
    }
    return {
      'id': 'conversion_reward',
      'on': 'trial_converted',
      if (raw.containsKey('when')) 'when': raw['when'],
      'value': raw['hours'],
      'unit': 'hours',
      'trigger': timing == 'immediate'
          ? 'immediate'
          : {
              'event': 'lesson_completed',
              'when': {
                'and': [
                  {
                    '==': [
                      {'var': 'lesson.type'},
                      'regular'
                    ]
                  },
                  {
                    'not': {'var': 'lesson.noShow'}
                  },
                ],
              },
            },
      if (timing != 'immediate')
        'maxPerEvent': raw['maxPerEvent'] ?? Rational.one,
      'redeemAs': 'conversionReward',
      'pricingVersion': raw['pricingVersion'],
      'expiry': raw['expiry'] ?? 'never',
      'onSourceDeleted': raw['onSourceDeleted'] ?? 'cancel',
      'onStudentMoved': raw['onStudentMoved'] ?? 'keep',
      'onRuleUpgrade': raw['onRuleUpgrade'] ?? 'keep',
      'onExpired': raw['onExpired'] ?? 'forfeit',
      'onSettled': raw['onSettled'] ?? 'keep',
      if (raw.containsKey('settlement')) 'settlement': raw['settlement'],
    };
  }
}
