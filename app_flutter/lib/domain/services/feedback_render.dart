import 'dart:convert';
import 'dart:math';

import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';

String simplifyFeedbackKnowledge(String label) {
  final parts = label
      .split(RegExp(r'[·・]'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
  var last = parts.isEmpty ? label.trim() : parts.last;
  last = last.replaceFirst(RegExp(r'^第[一二三四五六七八九十百零\d]+章\s*'), '');
  return last.trim();
}

const feedbackRequiredHeadings = [
  '【上课时间】',
  '【上课内容】',
  '【课堂表现】',
  '【课堂重点】',
  '【课后作业】',
  '【下节预告】',
];

String mergeFeedbackGroupHint({
  required List<String> labels,
  required String note,
}) {
  final parts = [
    if (labels.isNotEmpty) labels.join('、'),
    if (note.trim().isNotEmpty) note.trim(),
  ];
  return parts.join('；');
}

String renderFeedbackText({
  required String studentName,
  String subject = '',
  required Map<String, String> fieldValues,
  required List<LessonFeedbackVocab> selectedVocab,
  String signature = '',
  String dateLabel = '',
}) {
  final performance = selectedVocab
      .where(
        (item) =>
            item.groupKey == 'performance' ||
            item.groupKey.startsWith('performance_phrase:'),
      )
      .map((item) => item.label)
      .toList();
  final attitude = selectedVocab
      .where(
        (item) =>
            item.groupKey == 'attitude' ||
            item.groupKey.startsWith('attitude_phrase:'),
      )
      .map((item) => item.label)
      .toList();
  final suggestion = selectedVocab
      .where((item) => item.groupKey == 'suggestion')
      .map((item) => item.label)
      .toList();
  final classTime = (fieldValues['classTime'] ?? '').trim();
  final topic = (fieldValues['topic'] ?? '').trim();
  final keywords = (fieldValues['keywords'] ?? '').trim();
  final homework = (fieldValues['homework'] ?? '').trim();
  final nextRaw = (fieldValues['nextLesson'] ?? '').trim();
  final nextLesson = nextRaw.isEmpty ? '' : simplifyFeedbackKnowledge(nextRaw);
  final masteryPhrase = (fieldValues['masteryPhrase'] ?? '').trim();
  final performanceNote = (fieldValues['performanceNote'] ?? '').trim();
  final attitudeNote = (fieldValues['attitudeNote'] ?? '').trim();
  final suggestionNote = (fieldValues['suggestionNote'] ?? '').trim();
  final name = studentName.trim().isEmpty ? '同学' : studentName.trim();
  final content = topic.isNotEmpty
      ? topic
      : (subject.trim().isEmpty ? '' : '《${subject.trim()}》');
  final behavior = [
    ...performance,
    if (performanceNote.isNotEmpty) performanceNote,
    ...attitude,
    if (attitudeNote.isNotEmpty) attitudeNote,
  ];
  final focus = [
    if (keywords.isNotEmpty) keywords,
    if (masteryPhrase.isNotEmpty) masteryPhrase,
  ];
  final homeworkBody = [
    if (homework.isNotEmpty) homework,
    if (suggestion.isNotEmpty) suggestion.join('、'),
    if (suggestionNote.isNotEmpty) suggestionNote,
  ];

  final sections = [
    _feedbackSection('【上课时间】', classTime),
    _feedbackSection('【上课内容】', content.trim()),
    _feedbackSection('【课堂表现】', _joinFeedbackItems(behavior)),
    _feedbackSection('【课堂重点】', focus.join('\n')),
    _feedbackSection('【课后作业】', _joinFeedbackItems(homeworkBody)),
    _feedbackSection('【下节预告】', nextLesson),
  ].where((item) => item.isNotEmpty).toList();

  final buffer = StringBuffer();
  if (subject.trim().isEmpty) {
    buffer.writeln('$name家长您好，今天的反馈：');
  } else {
    buffer.writeln('$name家长您好，今天的《${subject.trim()}》反馈：');
  }
  if (sections.isNotEmpty) {
    buffer.writeln();
    buffer.write(sections.join('\n\n'));
  }
  if (signature.trim().isNotEmpty) {
    buffer.writeln();
    buffer.writeln();
    buffer.write(signature.trim());
  }
  if (dateLabel.trim().isNotEmpty) {
    buffer.writeln();
    buffer.write(dateLabel.trim());
  }
  return buffer.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

String _feedbackSection(String heading, String body) {
  final text = body.trim();
  if (text.isEmpty) return '';
  return '$heading\n$text';
}

String _joinFeedbackItems(List<String> items) {
  final parts = [
    for (final item in items)
      if (item.trim().isNotEmpty) item.trim(),
  ];
  if (parts.isEmpty) return '';
  final text = parts.join('、');
  return text.endsWith('。') ? text : '$text。';
}

final _masteryPhrases = <int, List<String>>{
  1: [
    '本节掌握偏弱，基础概念尚需系统梳理。',
    '跟课吃力，独立完成难度较大，需降低台阶拆分练习。',
  ],
  2: [
    '掌握仍较弱，能听懂部分讲解但迁移困难。',
    '简单模仿尚可，概念与步骤还不够牢固。',
  ],
  3: [
    '初步入门，已有基本印象，仍需加强基础训练。',
    '能跟着例题走，独立归纳与表达还偏弱。',
  ],
  4: [
    '掌握一般，核心内容大致听懂，熟练度不够。',
    '基础题尚可，综合性题目仍需提示。',
  ],
  5: [
    '掌握中等，主干知识基本清楚，细节需打磨。',
    '课堂跟进正常，独立解题偶有卡壳。',
  ],
  6: [
    '掌握较好，主干清楚，个别易错点需盯紧。',
    '跟课顺畅，独立完成常规题问题不大。',
  ],
  7: [
    '掌握良好，概念与方法较清晰，完成质量稳定。',
    '能独立分析多数题目，偶有细节失误。',
  ],
  8: [
    '掌握扎实，能较完整表述思路并迁移到变式。',
    '解题步骤清楚，正确率高，偶有粗心。',
  ],
  9: [
    '掌握优秀，理解深入，表达与迁移都比较到位。',
    '能主动发现易错点并自查，课堂生成质量高。',
  ],
  10: [
    '掌握出色，融会贯通，几乎无需重复讲解。',
    '能灵活选用方法，并说明适用条件。',
  ],
};

List<String> listMasteryScorePhrases(int score) =>
    _masteryPhrases[score] ?? const [];

String pickMasteryPhrase(int score, [Random? random]) {
  final list = listMasteryScorePhrases(score);
  if (list.isEmpty) return '';
  return list[(random ?? Random()).nextInt(list.length)];
}

Map<String, String> decodeFieldValues(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! Map) return {};
    return {
      for (final entry in decoded.entries) '${entry.key}': '${entry.value}',
    };
  } catch (_) {
    return {};
  }
}

List<String> decodeStringList(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return const [];
    return [for (final item in decoded) '$item'];
  } catch (_) {
    return const [];
  }
}
