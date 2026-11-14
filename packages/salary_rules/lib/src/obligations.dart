import 'calculator.dart';
import 'dates.dart';
import 'errors.dart';
import 'json_access.dart';
import 'obligation_template.dart';
import 'rational.dart';

const Set<String> obligationEventTypes = {
  'trial_converted', 'lesson_completed', 'source_deleted', 'student_moved', //
  'rule_upgrade',
};

const Set<String> obligationStatuses = {
  'active',
  'fulfilled',
  'expired',
  'cancelled'
};

/// 延迟权益处理：按「触发事件计价键、创建时间、obligation_id」的稳定顺序推进状态。
///
/// 调用方按权益的创建规则修订分组调用：同一次调用中的已有权益必须来自本规则包的模板。
/// 引擎只输出兑现指令（兑现多少、按哪个修订、用哪份学生资料计价）；兑现课的金额由
/// 调用方用 `pricingRevisionId` 对应修订的 session 阶段、配合 `pricingContext` 计算。
/// `origin` 的修订与学生资料都取自创建时快照，`current` 都取自兑现事件。
class ObligationProcessor {
  ObligationProcessor(this.engine);

  final SalaryRuleEngine engine;
  final Map<String, _State> _states = {};
  final List<Map<String, Object?>> _actions = [];
  final List<Map<String, Object?>> _redemptions = [];

  ObligationTemplate _template(String id, String path) {
    for (final t in engine.package.obligations) {
      if (t.id == id) return t;
    }
    throw RuleError('E_OBLIGATION_TEMPLATE', '权益模板「$id」不在本规则修订中；请按权益的创建修订分组处理',
        path: path);
  }

  Map<String, Object?> run(Object? rawInput) {
    const path = '/input';
    final input = asObject(rawInput, path, '延迟权益输入');
    checkKeys(input, const {'events', 'obligations', 'asOf'}, path, '延迟权益输入');
    if (input['obligations'] != null) {
      final list = asArray(
          input['obligations'], pointer(path, 'obligations'), 'obligations');
      for (var i = 0; i < list.length; i++) {
        final state = _State.parse(
            list[i], pointer(pointer(path, 'obligations'), i), this);
        if (_states.containsKey(state.id)) {
          throw RuleError('E_INPUT', '权益「${state.id}」重复',
              path: pointer(pointer(path, 'obligations'), i));
        }
        _states[state.id] = state;
      }
    }
    final events = <_Event>[];
    if (input['events'] != null) {
      final list = asArray(input['events'], pointer(path, 'events'), 'events');
      for (var i = 0; i < list.length; i++) {
        events.add(_Event.parse(list[i], pointer(pointer(path, 'events'), i)));
      }
    }
    events.sort((a, b) => a.key.compareTo(b.key));
    for (var i = 1; i < events.length; i++) {
      if (events[i].key.compareTo(events[i - 1].key) == 0) {
        throw RuleError(
            'E_INPUT', '事件「${events[i].id}」与「${events[i - 1].id}」的计价键完全相同',
            path: events[i].path);
      }
    }
    for (final event in events) {
      try {
        _process(event);
      } on RuleError catch (e) {
        throw RuleError(e.code, '事件「${event.id}」：${e.message}',
            path: e.path, via: e.via);
      }
    }
    final asOf = optionalString(input, 'asOf', path, '延迟权益输入');
    if (asOf != null)
      _expire(LocalDate.parse(asOf, pointer(path, 'asOf')), null);

    final states = _states.values.toList()..sort(_State.order);
    return {
      'obligations': [for (final s in states) s.toJson()],
      'byId': {
        for (final s in states)
          s.id: {
            'status': s.status,
            'remaining': s.remaining,
            'redeemedCount': s.redeemedCount,
            'triggerCount': s.triggerCount,
          },
      },
      'redemptions': _redemptions,
      'actions': _actions,
    };
  }

  List<_State> _sorted(bool Function(_State) test) =>
      _states.values.where(test).toList()..sort(_State.order);

  void _process(_Event e) {
    _expire(e.date, e.id);
    final ctx = engine.newContext(e.vars(engine));
    switch (e.type) {
      case 'source_deleted':
        for (final s in _sorted((s) =>
            s.sourceEventId == e.sourceEventId &&
            (s.status == 'active' || s.status == 'fulfilled'))) {
          _applyPolicy(s, e, 'onSourceDeleted', '来源事件已删除');
        }
        return;
      case 'student_moved':
        for (final s in _sorted(
            (s) => s.studentId == e.studentId && s.status == 'active')) {
          _applyPolicy(s, e, 'onStudentMoved', '学生已换机构');
        }
        return;
      case 'rule_upgrade':
        for (final s in _sorted((s) =>
            s.status == 'active' &&
            (e.institutionId == null || s.institutionId == e.institutionId))) {
          _applyPolicy(s, e, 'onRuleUpgrade', '规则已升级');
        }
        return;
    }
    for (final t in engine.package.obligations) {
      if (t.triggerEvent != e.type) continue;
      var redeemed = 0;
      for (final s in _sorted((s) =>
          s.templateId == t.id &&
          s.studentId == e.studentId &&
          s.status == 'active')) {
        ctx.vars = {...e.vars(engine), ...s.vars()};
        final cancel = t.cancelWhen;
        if (cancel != null && cancel.expr.boolean(ctx, '权益的 cancelWhen 条件')) {
          s.status = 'cancelled';
          _action(e, s, 'cancelled', 'cancelWhen 条件成立');
          continue;
        }
        final qualifies = t.triggerWhen == null ||
            t.triggerWhen!.expr.boolean(ctx, '权益的触发条件');
        if (!qualifies) continue;
        s.triggerCount++;
        if (s.triggerCount >= t.nth && redeemed < t.maxPerEvent) {
          _redeem(s, t, e);
          redeemed++;
        }
      }
    }
    for (final t in engine.package.obligations) {
      if (t.on != e.type) continue;
      ctx.vars = e.vars(engine);
      final when = t.when;
      if (when != null) {
        final creates = when.expr.boolean(ctx, '权益的创建条件');
        ctx.coverage?.outcome(when.expr.path, creates);
        if (!creates) continue;
      }
      final value = t.value.expr.number(ctx, '权益值');
      if (value.isNegative) {
        throw ctx.fail(t.value.expr, 'E_NEGATIVE', '权益值不能为负数');
      }
      if (value.isZero) continue;
      final id = '${t.id}:${e.id}';
      if (_states.containsKey(id)) continue;
      final state = _State(
        id: id,
        templateId: t.id,
        sourceEventId: e.id,
        studentId: e.studentId,
        institutionId: e.institutionId,
        revisionId: e.revisionId,
        created: e.key,
        createdDate: e.date,
        unit: t.unit,
        total: value,
        remaining: value,
        installments: t.installments,
        status: 'active',
        expiresOn: t.expiryDays == null ? null : e.date.addDays(t.expiryDays!),
        template: t,
        pricingContext: pricingContextOf(e.vars(engine)),
      );
      _states[id] = state;
      _action(e, state, 'created', null);
      if (t.immediate) _redeem(state, t, e);
    }
  }

  void _redeem(_State s, ObligationTemplate t, _Event e) {
    final origin = t.pricingVersion == 'origin';
    final context =
        origin ? s.pricingContext : pricingContextOf(e.vars(engine));
    if (context == null) {
      throw RuleError('E_OBLIGATION_SNAPSHOT',
          '权益「${s.id}」按创建时规则计价（origin），但快照中没有创建时的学生计价资料（pricingContext），无法兑现',
          path: e.path);
    }
    final last = s.installments - s.redeemedCount == 1;
    final units =
        last ? s.remaining : s.total / Rational.fromInt(s.installments);
    s.remaining -= units;
    s.redeemedCount++;
    if (s.remaining.isZero) {
      s.status = 'fulfilled';
    } else {
      engine.coverage?.obligation(s.templateId, 'partial');
    }
    s.redemptions.add({
      'eventId': e.id,
      'installment': s.redeemedCount,
      'units': units,
      'settled': false,
      'status': 'active',
    });
    _redemptions.add({
      'obligationId': s.id,
      'eventId': e.id,
      'installment': s.redeemedCount,
      'of': s.installments,
      'units': units,
      'unit': s.unit,
      'redeemAs': t.redeemAs,
      'pricingVersion': t.pricingVersion,
      'pricingRevisionId': origin ? s.revisionId : e.revisionId,
      'pricingContext': context,
    });
    _action(e, s, 'redeemed', null);
  }

  void _applyPolicy(_State s, _Event e, String policy, String reason) {
    final choice = s.template.policies[policy]!;
    if (choice == 'keep') {
      _action(e, s, 'kept', reason);
      return;
    }
    s.status = 'cancelled';
    _action(e, s, 'cancelled', reason);
    if (policy != 'onSourceDeleted') return;
    for (final r in s.redemptions) {
      if (r['status'] != 'active') continue;
      final settled = r['settled'] == true;
      if (settled && s.template.policies['onSettled'] == 'keep') {
        _action(e, s, 'kept_settled_redemption', '${r['eventId']}');
        continue;
      }
      r['status'] = settled ? 'reversed' : 'revoked';
      _action(e, s, settled ? 'reverse_redemption' : 'revoke_redemption',
          '${r['eventId']}');
    }
  }

  void _expire(LocalDate date, String? eventId) {
    for (final s in _sorted((s) =>
        s.status == 'active' &&
        s.expiresOn != null &&
        !(date < s.expiresOn!))) {
      s.status = 'expired';
      engine.coverage?.obligation(s.templateId, 'expired');
      _actions.add({
        'eventId': eventId,
        'obligationId': s.id,
        'action': 'expired',
        'reason': '到期作废（剩余 ${s.remaining.toCanonicalString()}）',
      });
    }
  }

  void _action(_Event e, _State s, String action, String? reason) {
    engine.coverage?.obligation(s.templateId, action);
    _actions.add({
      'eventId': e.id,
      'obligationId': s.id,
      'action': action,
      if (reason != null) 'reason': reason,
    });
  }
}

class _Event {
  _Event({
    required this.id,
    required this.type,
    required this.key,
    required this.date,
    required this.path,
    required this.json,
    this.studentId,
    this.institutionId,
    this.revisionId,
    this.sourceEventId,
  });

  final String id;
  final String type;
  final PricingKey key;
  final LocalDate date;
  final String path;
  final Map<String, Object?> json;
  final String? studentId;
  final String? institutionId;
  final String? revisionId;
  final String? sourceEventId;

  Map<String, Object?>? _vars;

  static const Set<String> keys = {
    'id', 'type', 'pricingKey', 'utc', 'date', 'revisionId', 'studentId', //
    'institutionId', 'lesson', 'student', 'grade', 'trial', 'sourceEventId',
    'toInstitutionId',
  };

  static _Event parse(Object? raw, String path) {
    final map = asObject(raw, path, '业务事件');
    checkKeys(map, keys, path, '业务事件');
    final type = requireString(map, 'type', path, '业务事件');
    if (!obligationEventTypes.contains(type)) {
      throw RuleError(
          'E_INPUT', '事件类型「$type」不支持；可选：${obligationEventTypes.join('、')}',
          path: pointer(path, 'type'));
    }
    final studentId = optionalString(map, 'studentId', path, '业务事件');
    if (studentId == null &&
        type != 'source_deleted' &&
        type != 'rule_upgrade') {
      throw RuleError('E_INPUT', '「$type」事件必须带 studentId', path: path);
    }
    final sourceEventId = optionalString(map, 'sourceEventId', path, '业务事件');
    if (type == 'source_deleted' && sourceEventId == null) {
      throw RuleError('E_INPUT', 'source_deleted 事件必须带 sourceEventId',
          path: path);
    }
    return _Event(
      id: requireString(map, 'id', path, '业务事件'),
      type: type,
      key: pricingKeyOf(map, path),
      date: LocalDate.parse(requireString(map, 'date', path, '业务事件'),
          pointer(path, 'date'), '事件本地日期'),
      path: path,
      json: map,
      studentId: studentId,
      institutionId: optionalString(map, 'institutionId', path, '业务事件'),
      revisionId: optionalString(map, 'revisionId', path, '业务事件'),
      sourceEventId: sourceEventId,
    );
  }

  Map<String, Object?> vars(SalaryRuleEngine engine) {
    final cached = _vars;
    if (cached != null) return cached;
    final facts = engine.facts;
    final lesson = json['lesson'];
    final student = json['student'];
    final grade = json['grade'] == null
        ? null
        : asObject(json['grade'], pointer(path, 'grade'), '年级');
    final studentGrade =
        student is Map<String, Object?> ? student['gradeKey'] : null;
    return _vars = {
      'event.id': id,
      'event.type': type,
      'event.date': date.toString(),
      if (lesson != null)
        ...facts.lesson(asObject(lesson, pointer(path, 'lesson'), '课次'),
            pointer(path, 'lesson')),
      ...facts.student(
          student == null
              ? null
              : asObject(student, pointer(path, 'student'), '学生'),
          pointer(path, 'student'),
          id: studentId),
      ...facts.grade((grade?['key'] ?? studentGrade) as String?,
          grade?['label'] as String?),
      ...facts.trial(json['trial'], pointer(path, 'trial')),
      'institution.id': institutionId,
    };
  }
}

/// 兑现课计价所需的学生资料，形状与单节课输入的 `student`、`grade`、`institution`
/// 相同，调用方可直接拼进 session 输入。`origin` 权益在创建时冻结这份资料，
/// `current` 权益在兑现事件时取当时的资料。
Map<String, Object?> pricingContextOf(Map<String, Object?> vars) {
  Map<String, Object?> fieldsOf(String owner) => {
        for (final e in vars.entries)
          if (e.key.startsWith('field.$owner.'))
            e.key.substring('field.$owner.'.length): e.value,
      };
  return {
    'student': {
      'id': vars['student.id'],
      'customHourlyRate': vars['student.customHourlyRate'],
      'fields': fieldsOf('student'),
    },
    'grade': {'key': vars['grade.key'], 'label': vars['grade.label']},
    'institution': {
      'id': vars['institution.id'],
      'fields': fieldsOf('institution'),
    },
  };
}

class _State {
  _State({
    required this.id,
    required this.templateId,
    required this.sourceEventId,
    required this.studentId,
    required this.institutionId,
    required this.revisionId,
    required this.created,
    required this.createdDate,
    required this.unit,
    required this.total,
    required this.remaining,
    required this.installments,
    required this.status,
    required this.expiresOn,
    required this.template,
    required this.pricingContext,
    this.redeemedCount = 0,
    this.triggerCount = 0,
    List<Map<String, Object?>>? redemptions,
  }) : redemptions = redemptions ?? [];

  final String id;
  final String templateId;
  final String sourceEventId;
  final String? studentId;
  final String? institutionId;
  final String? revisionId;
  final PricingKey created;
  final LocalDate createdDate;
  final String unit;
  final Rational total;
  Rational remaining;
  final int installments;
  String status;
  final LocalDate? expiresOn;
  final ObligationTemplate template;

  /// 创建时冻结的学生计价资料（见 [pricingContextOf]）。
  final Map<String, Object?>? pricingContext;
  int redeemedCount;
  int triggerCount;
  final List<Map<String, Object?>> redemptions;

  static int order(_State a, _State b) {
    final byCreated = a.created.compareTo(b.created);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }

  Map<String, Object?> vars() => {
        'obligation.id': id,
        'obligation.unit': unit,
        'obligation.total': total,
        'obligation.remaining': remaining,
        'obligation.createdDate': createdDate.toString(),
        'obligation.triggerCount': Rational.fromInt(triggerCount),
        'obligation.redeemedCount': Rational.fromInt(redeemedCount),
      };

  Map<String, Object?> toJson() => {
        'id': id,
        'templateId': templateId,
        'sourceEventId': sourceEventId,
        'studentId': studentId,
        'institutionId': institutionId,
        'revisionId': revisionId,
        'created': created.toJson(),
        'createdDate': createdDate.toString(),
        'unit': unit,
        'total': total,
        'remaining': remaining,
        'installments': installments,
        'redeemedCount': redeemedCount,
        'triggerCount': triggerCount,
        'status': status,
        'expiresOn': expiresOn?.toString(),
        'pricingVersion': template.pricingVersion,
        'redeemAs': template.redeemAs,
        'policies': template.policies,
        'pricingContext': pricingContext,
        'redemptions': redemptions,
      };

  static const Set<String> keys = {
    'id', 'templateId', 'sourceEventId', 'studentId', 'institutionId', //
    'revisionId', 'created', 'createdDate', 'unit', 'total', 'remaining',
    'installments', 'redeemedCount', 'triggerCount', 'status', 'expiresOn',
    'pricingVersion', 'redeemAs', 'policies', 'pricingContext', 'redemptions',
  };

  static _State parse(Object? raw, String path, ObligationProcessor processor) {
    const what = '已有权益';
    final map = asObject(raw, path, what);
    checkKeys(map, keys, path, what);
    final template = processor._template(
        requireString(map, 'templateId', path, what),
        pointer(path, 'templateId'));
    Rational number(String key) {
      final v = optionalNumber(map, key, path, what);
      if (v == null || v.isNegative) {
        throw RuleError('E_INPUT', '$what的 $key 必须是非负数字',
            path: pointer(path, key));
      }
      return v;
    }

    final status = requireString(map, 'status', path, what);
    if (!obligationStatuses.contains(status)) {
      throw RuleError('E_INPUT', '权益状态「$status」不支持',
          path: pointer(path, 'status'));
    }
    for (final key in const ['pricingVersion', 'redeemAs']) {
      final v = map[key];
      final expected =
          key == 'pricingVersion' ? template.pricingVersion : template.redeemAs;
      if (v != null && v != expected) {
        throw RuleError('E_INPUT', '$what的 $key 与创建它的规则修订不一致',
            path: pointer(path, key));
      }
    }
    final expires = optionalString(map, 'expiresOn', path, what);
    final redemptions = <Map<String, Object?>>[];
    if (map['redemptions'] != null) {
      final list = asArray(
          map['redemptions'], pointer(path, 'redemptions'), 'redemptions');
      for (var i = 0; i < list.length; i++) {
        final r =
            asObject(list[i], pointer(pointer(path, 'redemptions'), i), '兑现记录');
        redemptions.add(Map.of(r));
      }
    }
    Map<String, Object?>? pricingContext;
    if (map['pricingContext'] != null) {
      final contextPath = pointer(path, 'pricingContext');
      pricingContext = asObject(map['pricingContext'], contextPath, '计价资料快照');
      checkKeys(pricingContext, const {'student', 'grade', 'institution'},
          contextPath, '计价资料快照');
    }
    return _State(
      id: requireString(map, 'id', path, what),
      templateId: template.id,
      sourceEventId: requireString(map, 'sourceEventId', path, what),
      studentId: optionalString(map, 'studentId', path, what),
      institutionId: optionalString(map, 'institutionId', path, what),
      revisionId: optionalString(map, 'revisionId', path, what),
      created: pricingKeyOf({'pricingKey': map['created']}, path),
      createdDate: LocalDate.parse(
          requireString(map, 'createdDate', path, what),
          pointer(path, 'createdDate')),
      unit: requireString(map, 'unit', path, what),
      total: number('total'),
      remaining: number('remaining'),
      installments: optionalInt(map, 'installments', path, what, min: 1) ?? 1,
      status: status,
      expiresOn: expires == null
          ? null
          : LocalDate.parse(expires, pointer(path, 'expiresOn')),
      template: template,
      pricingContext: pricingContext,
      redeemedCount: optionalInt(map, 'redeemedCount', path, what) ?? 0,
      triggerCount: optionalInt(map, 'triggerCount', path, what) ?? 0,
      redemptions: redemptions,
    );
  }
}
