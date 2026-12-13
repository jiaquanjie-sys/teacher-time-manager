import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/location_label.dart';

/// 课表色块设计高度（1 小时格）。字体按 hourHeight / 该值等比缩放。
const kAgendaDesignHourHeight = 48.0;

/// 默认 8:00–23:00 共 15 格；格高按此基准计算，时段变长时滚动而非压扁表格。
const kAgendaReferenceGridHours = 15;

double agendaFontScale(double hourHeight) =>
    hourHeight / kAgendaDesignHourHeight;

/// 短于约 51 分钟的色块视为被格高压缩，需缩小字号/间距以免裁字。
const kAgendaCompactHeightRatio = 0.85;

/// 被时间块压矮时的字号 / 间距；满格（约 1 小时）保持原排版。
class AgendaBlockTypography {
  const AgendaBlockTypography({
    required this.titleSize,
    required this.detailSize,
    required this.iconSize,
    required this.paddingLeft,
    required this.paddingRight,
    required this.paddingVertical,
    required this.lineHeight,
    required this.showDetail,
    required this.gapAfterTitle,
    required this.compact,
  });

  final double titleSize;
  final double detailSize;
  final double iconSize;
  final double paddingLeft;
  final double paddingRight;
  final double paddingVertical;
  final double lineHeight;
  final bool showDetail;
  final double gapAfterTitle;
  final bool compact;

  double get shortGap => paddingLeft <= 4 ? 2.0 : 4.0;
}

AgendaBlockTypography agendaBlockTypography({
  required double blockHeight,
  required double hourHeight,
}) {
  final base = agendaFontScale(hourHeight);
  final safeHour = hourHeight <= 0 ? kAgendaDesignHourHeight : hourHeight;
  final heightRatio = blockHeight / safeHour;
  if (heightRatio >= kAgendaCompactHeightRatio) {
    return AgendaBlockTypography(
      titleSize: 12 * base,
      detailSize: 11 * base,
      iconSize: (12 * base).clamp(7.5, 15.0),
      paddingLeft: 6.0,
      paddingRight: 2.0,
      paddingVertical: 4.0,
      lineHeight: 1.15,
      showDetail: true,
      gapAfterTitle: 1.0,
      compact: false,
    );
  }

  final clamped = heightRatio.clamp(0.28, kAgendaCompactHeightRatio);
  final shortFactor =
      (0.52 + 0.48 * (clamped / kAgendaCompactHeightRatio)).clamp(0.52, 1.0);
  final scale = (base * shortFactor).clamp(0.48, base < 1 ? 1.0 : base);
  final veryShort = heightRatio < 0.42;
  final short = heightRatio < 0.72;

  return AgendaBlockTypography(
    titleSize: 12 * scale,
    detailSize: 11 * scale * (short ? 0.94 : 1),
    iconSize: (12 * scale).clamp(7.5, 15.0),
    paddingLeft: short ? 4.0 : 6.0,
    paddingRight: short ? 1.0 : 2.0,
    paddingVertical: veryShort ? 1.0 : (short ? 2.0 : 4.0),
    lineHeight: veryShort ? 1.0 : (short ? 1.05 : 1.15),
    showDetail: !veryShort,
    gapAfterTitle: veryShort ? 0 : (short ? 0.5 : 1.0),
    compact: true,
  );
}

double agendaHourHeight({
  required double availableHeight,
  required int gridHours,
  int referenceGridHours = kAgendaReferenceGridHours,
}) {
  final fitHours = referenceGridHours > 0
      ? referenceGridHours
      : (gridHours > 0 ? gridHours : 1);
  final safeAvailable =
      availableHeight <= 0 ? fitHours * 40.0 : availableHeight;
  final raw = safeAvailable / fitHours;
  // 时段长于基准时不得用上限把格高压矮，否则大屏上仍塞得下、无法滚动。
  if (gridHours > fitHours) {
    return raw < 12 ? 12.0 : raw;
  }
  return raw.clamp(22.0, 96.0);
}

int minutesFromGridStart(String iso, int gridStartHour) {
  final date = DateTime.tryParse(iso);
  if (date == null) return 0;
  final local = date.isUtc ? date.toLocal() : date;
  return local.hour * 60 + local.minute - gridStartHour * 60;
}

List<LaidOutAgendaBlock> layoutDayBlocks(
  WeekAgendaDay day,
  int gridStartHour,
  int gridEndHour,
) {
  final gridMinutes = (gridEndHour - gridStartHour) * 60;
  final sorted = [...day.blocks]
    ..sort((left, right) => left.start.compareTo(right.start));
  final lanes = <List<int>>[];
  final laidOut = <LaidOutAgendaBlock>[];

  for (final block in sorted) {
    final startMin = minutesFromGridStart(block.start, gridStartHour);
    final endMin = minutesFromGridStart(block.end, gridStartHour);
    if (endMin <= 0 || startMin >= gridMinutes) continue;

    final startMs = (startMin < 0 ? 0 : startMin) * 60000;
    final clippedEnd = endMin > gridMinutes ? gridMinutes : endMin;
    final endMs = clippedEnd * 60000;

    var lane = 0;
    while (lane < lanes.length) {
      final last = lanes[lane].last;
      if (last <= startMs) break;
      lane += 1;
    }
    if (lane == lanes.length) {
      lanes.add([]);
    }
    lanes[lane].add(endMs);
    laidOut.add(LaidOutAgendaBlock(block: block, lane: lane, laneCount: 1));
  }

  final laneCount = lanes.isEmpty ? 1 : lanes.length;
  return [
    for (final item in laidOut)
      LaidOutAgendaBlock(
          block: item.block, lane: item.lane, laneCount: laneCount),
  ];
}

String? tutoringGradeLabel(AgendaBlock block) {
  final fromMeta = block.meta?.gradeLabel?.trim();
  if (fromMeta != null && fromMeta.isNotEmpty) return fromMeta;
  final level = block.meta?.gradeLevel;
  if (level != null && isGradeLevel(level)) {
    return gradeLevelLabels[level];
  }
  if (level != null && level.trim().isNotEmpty) return level.trim();
  return null;
}

String tutoringMetaLine(AgendaBlock block) {
  final grade = tutoringGradeLabel(block);
  final time =
      '${formatAgendaTime(block.start)}–${formatAgendaTime(block.end)}';
  final label = grade == null ? time : '$grade · $time';
  return block.meta?.sessionStatus == 'no_show' ? '鸽子课 · $label' : label;
}

String? schoolPlaceLine(AgendaBlock block) {
  if (block.category != AgendaCategory.school) return null;
  final line =
      formatSchoolPlaceLine(block.meta?.location, block.meta?.className);
  return line.isEmpty ? null : line;
}

bool _isOrphanTutoring(AgendaBlockMeta? meta) {
  return meta?.scheduleMissing == true || meta?.orphanSession == true;
}

String? blockBadge(AgendaBlock block) {
  final meta = block.meta;
  if (block.category == AgendaCategory.custom) {
    if (meta?.completionStatus == 'completed') return '已完成';
    final type = meta?.typeLabel?.trim();
    return (type != null && type.isNotEmpty) ? '待办 · $type' : '待办';
  }
  if (block.category != AgendaCategory.tutoring) return null;
  if (meta?.sessionStatus == 'no_show') return '鸽子课 · 学生未出勤';
  if (meta?.lessonType == 'trial') {
    final kind = switch (meta?.trialKind) {
      'expand' => '扩科',
      'new_sign' => '新签',
      _ => null,
    };
    final head = kind == null ? '试听' : '试听·$kind';
    return meta?.salaryAmount != null
        ? '$head ¥${meta!.salaryAmount!.toStringAsFixed(2)}'
        : head;
  }
  final orphan = _isOrphanTutoring(meta);
  if (meta?.completionStatus == 'completed') {
    if (orphan) {
      return meta?.salaryAmount != null
          ? '已上·游离 ¥${meta!.salaryAmount!.toStringAsFixed(2)}'
          : '已上·游离';
    }
    return meta?.salaryAmount != null
        ? '¥${meta!.salaryAmount!.toStringAsFixed(2)}'
        : '已上';
  }
  if (orphan) return '待上·游离';
  return '待上';
}

/// 课块上与学生名同行的薪资，不含状态前缀。
String? blockSalaryLabel(AgendaBlock block) {
  final amount = block.meta?.salaryAmount;
  if (amount == null || amount <= 0) {
    return block.category == AgendaCategory.custom ? null : (amount == null ? null : '¥${amount.toStringAsFixed(2)}');
  }
  if (block.category == AgendaCategory.custom) {
    return '任务薪资 ¥${amount.toStringAsFixed(2)}';
  }
  return '¥${amount.toStringAsFixed(2)}';
}

/// 周视图学生筛选（对照 WeekAgendaPanel.vue `blockMatchesStudentFilter`）。
bool blockMatchesStudentFilter({
  required AgendaBlock block,
  required String filterClassId,
  required String selectedStudentName,
}) {
  if (filterClassId.isEmpty) return true;
  if (block.category != AgendaCategory.tutoring) return false;
  if (block.meta?.classId == filterClassId) return true;
  if (block.meta?.lessonType != 'trial' || selectedStudentName.isEmpty) {
    return false;
  }
  return (block.meta?.className?.trim() ?? '') == selectedStudentName.trim();
}
