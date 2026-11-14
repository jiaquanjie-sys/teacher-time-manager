class LessonFeedbackTemplate {
  const LessonFeedbackTemplate({
    required this.id,
    required this.name,
    required this.kind,
    required this.structureJson,
    required this.bodyTemplate,
    required this.isBuiltin,
    required this.isActive,
    required this.sortOrder,
  });

  final String id;
  final String name;
  final String kind;
  final String structureJson;
  final String bodyTemplate;
  final bool isBuiltin;
  final bool isActive;
  final int sortOrder;
}

class LessonFeedbackVocab {
  const LessonFeedbackVocab({
    required this.id,
    required this.groupKey,
    required this.label,
    required this.sortOrder,
    required this.isActive,
  });

  final String id;
  final String groupKey;
  final String label;
  final int sortOrder;
  final bool isActive;
}

class LessonFeedbackRecord {
  const LessonFeedbackRecord({
    required this.id,
    required this.sessionId,
    required this.classId,
    required this.studentName,
    required this.templateId,
    required this.fieldValuesJson,
    required this.selectedVocabIdsJson,
    required this.generatedText,
    required this.teacherSignature,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String sessionId;
  final String? classId;
  final String studentName;
  final String? templateId;
  final String fieldValuesJson;
  final String selectedVocabIdsJson;
  final String generatedText;
  final String teacherSignature;
  final String createdAt;
  final String updatedAt;
}

class LessonFeedbackComposeContext {
  const LessonFeedbackComposeContext({
    required this.sessionId,
    required this.studentName,
    required this.subject,
    required this.classId,
    this.gradeLevel = '',
    this.gradeLabel = '',
    this.textbookVersion = '',
    this.textbookEditionId = '',
    this.classTime = '',
  });

  final String sessionId;
  final String studentName;
  final String subject;
  final String classId;
  final String gradeLevel;
  final String gradeLabel;
  final String textbookVersion;
  final String textbookEditionId;
  final String classTime;
}

const vocabGroupLabels = <String, String>{
  'performance': '表现',
  'attitude': '态度',
  'suggestion': '建议',
  'custom': '自定义',
};
