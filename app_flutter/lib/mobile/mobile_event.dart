import 'package:crypto/crypto.dart';
import 'dart:convert';
import '../domain/models/agenda.dart';
import '../domain/models/tutoring.dart';
import '../domain/services/grade_salary.dart';

/// 稳定课程类型。展示和筛选只认这个枚举，不看中文标题。
enum MobileKind { school, tutoring, other }

/// 单次课酬是否可以按现有规则归属到这一节课。
enum PayTrust {
  /// 非计薪日程。
  none,

  /// 已有可归属的单次金额，单位是分。
  lesson,

  /// 应计薪，但没有可信金额。不能显示成 ¥0。
  missing,

  /// 只存在周期规则，不能拆到单次课。
  period,
}

int? fenFromYuan(double? yuan) {
  if (yuan == null || yuan.isNaN || yuan.isInfinite) return null;
  return (roundMoney(yuan) * 100).round();
}

MobileKind mobileKindFromName(String? raw) => switch (raw) {
      'school' => MobileKind.school,
      'tutoring' => MobileKind.tutoring,
      'other' => MobileKind.other,
      _ => MobileKind.other,
    };

PayTrust payTrustFromName(String? raw) => switch (raw) {
      'none' => PayTrust.none,
      'lesson' => PayTrust.lesson,
      'missing' => PayTrust.missing,
      'period' => PayTrust.period,
      _ => PayTrust.missing,
    };

class MobileEvent {
  const MobileEvent(
      {required this.id,
      required this.title,
      required this.start,
      required this.end,
      required this.category,
      this.location = '',
      this.notes = '',
      this.completed = false,
      this.kindName,
      this.sourceId = '',
      this.shortTitle = '',
      this.className = '',
      this.institutionId = '',
      this.institution = '',
      this.periodLabel = '',
      this.teachingWeek,
      this.semesterName = '',
      this.status = '',
      this.rescheduled = false,
      this.payFen,
      this.payTrustName,
      this.paySummary = '',
      this.settled = false,
      this.durationMinutes});

  final String id, title, category, location, notes;
  final DateTime start, end;
  final bool completed;

  /// `school` / `tutoring` / `other`。旧缓存没有该字段时按 id 前缀和类别回退。
  final String? kindName;
  final String sourceId, shortTitle, className, institutionId, institution;
  final String periodLabel, semesterName, status, paySummary;
  final int? teachingWeek, payFen, durationMinutes;
  final String? payTrustName;
  final bool rescheduled, settled;

  int get notificationId {
    final bytes = sha256.convert(utf8.encode(id)).bytes;
    return ((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]) &
        0x7fffffff;
  }

  /// 计薪和跨日去重用的实例键。同一节课的日切片共用一个键。
  String get instanceKey => sourceId.isEmpty ? id : sourceId;

  MobileKind get kind {
    switch (kindName) {
      case 'school':
        return MobileKind.school;
      case 'tutoring':
        return MobileKind.tutoring;
      case 'other':
        return MobileKind.other;
    }
    if (id.startsWith('school:')) return MobileKind.school;
    if (id.startsWith('tutoring:')) return MobileKind.tutoring;
    if (category == '学校课程') return MobileKind.school;
    if (category == '课外辅导') return MobileKind.tutoring;
    return MobileKind.other;
  }

  PayTrust get payTrust {
    switch (payTrustName) {
      case 'none':
        return PayTrust.none;
      case 'lesson':
        return PayTrust.lesson;
      case 'missing':
        return PayTrust.missing;
      case 'period':
        return PayTrust.period;
    }
    if (kind == MobileKind.other) return PayTrust.none;
    if (payFen != null) return PayTrust.lesson;
    return PayTrust.missing;
  }

  bool get countsAsCourse =>
      kind == MobileKind.school || kind == MobileKind.tutoring;

  String get kindLabel => switch (kind) {
        MobileKind.school => '学校课',
        MobileKind.tutoring => '辅导课',
        MobileKind.other => '其他',
      };

  String get displayShort {
    final short = shortTitle.trim();
    if (short.isNotEmpty) return short;
    final paren = title.indexOf('（');
    if (paren > 0) return title.substring(0, paren).trim();
    return title;
  }

  MobileEvent copyWith(
          {String? institution,
          String? periodLabel,
          int? teachingWeek,
          bool setTeachingWeek = false,
          String? semesterName,
          int? payFen,
          bool clearPay = false,
          String? payTrustName,
          String? paySummary,
          bool? settled}) =>
      MobileEvent(
          id: id,
          title: title,
          start: start,
          end: end,
          category: category,
          location: location,
          notes: notes,
          completed: completed,
          kindName: kindName ?? kind.name,
          sourceId: sourceId,
          shortTitle: shortTitle,
          className: className,
          institutionId: institutionId,
          institution: institution ?? this.institution,
          periodLabel: periodLabel ?? this.periodLabel,
          teachingWeek:
              setTeachingWeek ? teachingWeek : (teachingWeek ?? this.teachingWeek),
          semesterName: semesterName ?? this.semesterName,
          status: status,
          rescheduled: rescheduled,
          payFen: clearPay ? null : (payFen ?? this.payFen),
          payTrustName: payTrustName ?? this.payTrustName,
          paySummary: paySummary ?? this.paySummary,
          settled: settled ?? this.settled,
          durationMinutes: durationMinutes);

  factory MobileEvent.fromBlock(AgendaBlock b,
      {String notes = '',
      int? teachingWeek,
      String semesterName = '',
      String institutionName = ''}) {
    final kind = switch (b.category) {
      AgendaCategory.school => MobileKind.school,
      AgendaCategory.tutoring => MobileKind.tutoring,
      AgendaCategory.custom => MobileKind.other,
    };
    final occurrence = b.meta?.occurrenceKey?.trim() ?? '';
    final source =
        occurrence.isEmpty ? '' : '${b.category.name}:$occurrence';
    final subject = b.meta?.subject?.trim() ?? '';
    final fen = kind == MobileKind.tutoring
        ? fenFromYuan(b.meta?.salaryAmount)
        : null;
    final trust = switch (kind) {
      MobileKind.other => PayTrust.none,
      MobileKind.school => PayTrust.missing,
      MobileKind.tutoring =>
        fen == null ? PayTrust.missing : PayTrust.lesson,
    };
    final summary = switch (trust) {
      PayTrust.lesson => '按现有计薪规则估算，不是实发工资',
      PayTrust.missing => '当前没有可归属到这一节课的课酬规则',
      PayTrust.period => '周期规则未拆到单次课',
      PayTrust.none => '',
    };
    return MobileEvent(
        id: '${b.category.name}:${b.id}:${b.meta?.occurrenceKey ?? b.start}',
        title: b.title,
        start: DateTime.parse(b.start).toLocal(),
        end: DateTime.parse(b.end).toLocal(),
        category: switch (b.category) {
          AgendaCategory.school => '学校课程',
          AgendaCategory.tutoring => '课外辅导',
          AgendaCategory.custom => b.meta?.typeLabel ?? '任务',
        },
        location: b.meta?.location ?? '',
        notes: notes,
        completed: b.meta?.completionStatus == 'completed' ||
            b.meta?.sessionStatus == 'completed',
        kindName: kind.name,
        sourceId: source,
        shortTitle: subject.isNotEmpty ? subject : _titleWithoutInstitution(b.title),
        className: kind == MobileKind.other ? '' : (b.meta?.className ?? ''),
        institutionId: b.meta?.institutionId ?? '',
        institution: institutionName,
        teachingWeek: teachingWeek,
        semesterName: semesterName,
        status: b.meta?.sessionStatus ?? b.meta?.completionStatus ?? '',
        rescheduled: b.meta?.rescheduledSession ?? false,
        payFen: fen,
        payTrustName: trust.name,
        paySummary: summary,
        settled: trust == PayTrust.lesson && (b.meta?.salarySettled ?? false),
        durationMinutes: b.meta?.durationMinutes);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String(),
        'category': category,
        'location': location,
        'notes': notes,
        'completed': completed,
        'kind': kind.name,
        'sourceId': sourceId,
        'shortTitle': shortTitle,
        'className': className,
        'institutionId': institutionId,
        'institution': institution,
        'periodLabel': periodLabel,
        if (teachingWeek != null) 'teachingWeek': teachingWeek,
        'semesterName': semesterName,
        'status': status,
        'rescheduled': rescheduled,
        if (payFen != null) 'payFen': payFen,
        'payTrust': payTrust.name,
        'paySummary': paySummary,
        'settled': settled,
        if (durationMinutes != null) 'durationMinutes': durationMinutes,
      };

  factory MobileEvent.fromJson(Map<String, dynamic> j) => MobileEvent(
      id: j['id'] as String,
      title: j['title'] as String,
      start: DateTime.parse(j['start'] as String).toLocal(),
      end: DateTime.parse(j['end'] as String).toLocal(),
      category: j['category'] as String,
      location: j['location'] as String? ?? '',
      notes: j['notes'] as String? ?? '',
      completed: j['completed'] == true,
      kindName: j['kind'] as String?,
      sourceId: j['sourceId'] as String? ?? '',
      shortTitle: j['shortTitle'] as String? ?? '',
      className: j['className'] as String? ?? '',
      institutionId: j['institutionId'] as String? ?? '',
      institution: j['institution'] as String? ?? '',
      periodLabel: j['periodLabel'] as String? ?? '',
      teachingWeek: (j['teachingWeek'] as num?)?.toInt(),
      semesterName: j['semesterName'] as String? ?? '',
      status: j['status'] as String? ?? '',
      rescheduled: j['rescheduled'] == true,
      payFen: (j['payFen'] as num?)?.toInt(),
      payTrustName: j['payTrust'] as String?,
      paySummary: j['paySummary'] as String? ?? '',
      settled: j['settled'] == true,
      durationMinutes: (j['durationMinutes'] as num?)?.toInt());
}

String _titleWithoutInstitution(String title) {
  final trimmed = title.trim();
  final paren = trimmed.indexOf('（');
  if (paren > 0) return trimmed.substring(0, paren).trim();
  return trimmed;
}

/// 全职/阶梯等周期规则不能拆成单次金额。规则包模式沿用已经投影好的单次结果。
MobileEvent applyInstitutionPay(MobileEvent event, SalaryInstitution? institution) {
  if (event.kind != MobileKind.tutoring || institution == null) return event;
  if (institution.calcMode == 'rules') return event;
  final complex = institution.complexSalaryRule;
  if (complex != null && complex.isUsable) {
    return event.copyWith(
        clearPay: true,
        payTrustName: PayTrust.period.name,
        paySummary: '全职或阶梯规则按周期结算，不拆到单次课',
        settled: false);
  }
  return event;
}

List<MobileEvent> reminderEvents(
        List<MobileEvent> events, DateTime now, int lead) =>
    events
        .where((e) =>
            !e.completed &&
            e.start.subtract(Duration(minutes: lead)).isAfter(now) &&
            e.start.isBefore(now.add(const Duration(days: 7))))
        .take(300)
        .toList();

bool upcomingChanged(
    List<MobileEvent> old, List<MobileEvent> next, DateTime now) {
  // Midnight rollover must not report expired tasks as remote deletions.
  final until = now.add(const Duration(days: 7));
  String relevant(List<MobileEvent> events) => jsonEncode(events
      .where((e) => e.end.isAfter(now) && e.start.isBefore(until))
      .map((e) => e.toJson())
      .toList());
  return relevant(old) != relevant(next);
}
