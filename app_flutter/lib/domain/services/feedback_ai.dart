import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/services/feedback_render.dart';

const defaultFeedbackAiSystemPrompt = '''
你是课外辅导老师，根据老师提供的观察线索和补充说明，写一段给家长看的课后反馈。

词条和关键词只是要点，不是成稿：
- 必须把要点融合成通顺的家长口吻段落，写成新的句子
- 禁止用顿号把标签原文串成一句。反例：「认真听讲、积极回答、主动提问。」正例：「这节课听讲很专注，会主动举手，遇到卡壳也会追问。」
- 补充说明必须写进对应栏目，不要当附录粘贴，也不要漏掉
- 「掌握情况参考」只作程度参考，必须改写成这节课的具体判断，不要照抄原句
- 不要编造老师没提到的分数、页码、家庭情况或具体考题编号
- 语气亲切、具体，避免空套话
- 只输出有内容的栏目。可用标题（必须使用中文方括号【】，不得改写、不得合并、不得改成 Markdown）仅限：
【上课时间】
【上课内容】
【课堂表现】
【课堂重点】
【课后作业】
【下节预告】
- 每个标题单独一行，下一行写对应内容
- 某项没有信息时，整段（含标题）都不要写，不要输出“空”“无”“未填”
- 不要复述填写清单，不要输出“学生：”“科目：”“掌握程度：”“线索：”这类条目
- 直接输出给家长看的正文
- 不要增加其他带【】的标题
- 若提供了署名或日期，放在已输出栏目之后
''';

const feedbackAiSystemPrompt = defaultFeedbackAiSystemPrompt;

String resolveFeedbackAiSystemPrompt(LlmSettings settings) {
  final custom = settings.feedbackPrompt.trim();
  return custom.isEmpty ? defaultFeedbackAiSystemPrompt : custom;
}

class FeedbackAiDraftInput {
  const FeedbackAiDraftInput({
    required this.studentName,
    required this.subject,
    required this.fieldValues,
    required this.selectedVocab,
    this.signature = '',
    this.dateLabel = '',
  });

  final String studentName;
  final String subject;
  final Map<String, String> fieldValues;
  final List<LessonFeedbackVocab> selectedVocab;
  final String signature;
  final String dateLabel;
}

bool hasFeedbackAiHints({
  required Map<String, String> fieldValues,
  required List<LessonFeedbackVocab> selectedVocab,
}) {
  if (selectedVocab.isNotEmpty) return true;
  for (final key in [
    'keywords',
    'topic',
    'homework',
    'nextLesson',
    'masteryPhrase',
    'performanceNote',
    'attitudeNote',
    'suggestionNote',
  ]) {
    if ((fieldValues[key] ?? '').trim().isNotEmpty) return true;
  }
  return false;
}

String buildFeedbackAiUserPrompt(FeedbackAiDraftInput input) {
  if (!hasFeedbackAiHints(
    fieldValues: input.fieldValues,
    selectedVocab: input.selectedVocab,
  )) {
    throw const AppException('请先勾选词条，或填写关键词、知识点、作业等要点');
  }
  final lines = <String>[
    '根据下列课堂线索写家长可见的课后反馈。线索不是成稿，必须改写成连贯句子，禁止用顿号把标签原文串起来。未列出的项不要写。',
    _filledLine('学生', input.studentName),
    _filledLine('科目', input.subject),
    _filledLine('上课时间', input.fieldValues['classTime']),
    _filledLine('上课内容/知识点', input.fieldValues['topic']),
    if ((input.fieldValues['masteryScore'] ?? '').trim().isNotEmpty)
      '掌握程度：${input.fieldValues['masteryScore']!.trim()}/10（仅作参考）',
    _filledLine('掌握情况参考（须改写，勿照抄）', input.fieldValues['masteryPhrase']),
    ..._groupPromptLines(
      selectedVocab: input.selectedVocab,
      groupKey: 'performance',
      label: '课堂表现',
      fieldValues: input.fieldValues,
      noteKey: 'performanceNote',
    ),
    ..._groupPromptLines(
      selectedVocab: input.selectedVocab,
      groupKey: 'attitude',
      label: '学习态度',
      fieldValues: input.fieldValues,
      noteKey: 'attitudeNote',
    ),
    ..._groupPromptLines(
      selectedVocab: input.selectedVocab,
      groupKey: 'suggestion',
      label: '建议',
      fieldValues: input.fieldValues,
      noteKey: 'suggestionNote',
    ),
    _filledLine('课堂重点线索', input.fieldValues['keywords']),
    _filledLine('课后作业', input.fieldValues['homework']),
    _filledLine('下节预告', _nextLesson(input.fieldValues['nextLesson'])),
    _filledLine('署名', input.signature),
    _filledLine('日期', input.dateLabel),
  ].where((item) => item.trim().isNotEmpty).toList();
  return lines.join('\n');
}

List<Map<String, String>> buildFeedbackAiMessages(
  FeedbackAiDraftInput input, {
  String? systemPrompt,
}) {
  return [
    {
      'role': 'system',
      'content': (systemPrompt ?? defaultFeedbackAiSystemPrompt).trim(),
    },
    {'role': 'user', 'content': buildFeedbackAiUserPrompt(input)},
    {
      'role': 'user',
      'content':
          '请直接写出给家长看的反馈正文。每个栏目写成 1～3 句连贯的话，覆盖线索含义，不要把标签用顿号连成一句，也不要重复上述条目清单。',
    },
  ];
}

bool looksLikeFeedbackAiPrompt(String text) {
  final raw = text.trim();
  if (raw.isEmpty) return false;
  return raw.contains('只输出有内容的栏目') ||
      raw.contains('根据下列已填信息写家长可见') ||
      raw.contains('根据下列课堂线索写家长可见') ||
      raw.contains('请直接写出给家长看的反馈正文') ||
      raw.contains('课堂重点/关键词：') ||
      raw.contains('课堂重点线索：') ||
      raw.contains('掌握情况提示：') ||
      raw.contains('掌握情况参考（须改写，勿照抄）：') ||
      raw.contains('线索不是成稿') ||
      (raw.contains('（未填）') && raw.contains('学生：'));
}

String _filledLine(String label, String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return '';
  return '$label：$text';
}

List<String> _groupPromptLines({
  required List<LessonFeedbackVocab> selectedVocab,
  required String groupKey,
  required String label,
  required Map<String, String> fieldValues,
  required String noteKey,
}) {
  final chips = _labels(selectedVocab, groupKey);
  final note = (fieldValues[noteKey] ?? '').trim();
  return [
    if (chips.isNotEmpty) '$label线索：$chips',
    if (note.isNotEmpty) '$label补充：$note',
  ];
}

String _labels(List<LessonFeedbackVocab> items, String group) {
  return items
      .where(
        (item) =>
            item.groupKey == group ||
            item.groupKey.startsWith('${group}_phrase:'),
      )
      .map((item) => item.label)
      .join('、');
}

String _nextLesson(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return '';
  return simplifyFeedbackKnowledge(text);
}
