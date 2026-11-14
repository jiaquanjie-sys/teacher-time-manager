enum CurriculumStage { junior, senior }

class CurriculumChapter {
  const CurriculumChapter({
    required this.id,
    required this.title,
    this.sections = const [],
  });

  final String id;
  final String title;
  final List<String> sections;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        if (sections.isNotEmpty) 'sections': sections,
      };

  factory CurriculumChapter.fromJson(Map<String, Object?> json) {
    final rawSections = json['sections'];
    return CurriculumChapter(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      sections: rawSections is List
          ? [for (final item in rawSections) '$item']
          : const [],
    );
  }
}

class CurriculumBook {
  const CurriculumBook({
    required this.id,
    required this.name,
    this.chapters = const [],
  });

  final String id;
  final String name;
  final List<CurriculumChapter> chapters;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'chapters': [for (final item in chapters) item.toJson()],
      };

  factory CurriculumBook.fromJson(Map<String, Object?> json) {
    final raw = json['chapters'];
    return CurriculumBook(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      chapters: raw is List
          ? [
              for (final item in raw)
                if (item is Map<String, Object?>)
                  CurriculumChapter.fromJson(item)
                else if (item is Map)
                  CurriculumChapter.fromJson(item.cast<String, Object?>()),
            ]
          : const [],
    );
  }
}

class CurriculumEdition {
  const CurriculumEdition({
    required this.id,
    required this.stage,
    required this.subject,
    required this.version,
    this.books = const [],
  });

  final String id;
  final CurriculumStage stage;
  final String subject;
  final String version;
  final List<CurriculumBook> books;

  Map<String, Object?> toJson() => {
        'id': id,
        'stage': stage == CurriculumStage.senior ? 'senior' : 'junior',
        'subject': subject,
        'version': version,
        'books': [for (final item in books) item.toJson()],
      };

  factory CurriculumEdition.fromJson(Map<String, Object?> json) {
    final raw = json['books'];
    return CurriculumEdition(
      id: '${json['id'] ?? ''}',
      stage: '${json['stage']}' == 'senior'
          ? CurriculumStage.senior
          : CurriculumStage.junior,
      subject: '${json['subject'] ?? ''}',
      version: '${json['version'] ?? ''}',
      books: raw is List
          ? [
              for (final item in raw)
                if (item is Map<String, Object?>)
                  CurriculumBook.fromJson(item)
                else if (item is Map)
                  CurriculumBook.fromJson(item.cast<String, Object?>()),
            ]
          : const [],
    );
  }
}

class CustomKnowledgeTopic {
  const CustomKnowledgeTopic({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String label;
  final String createdAt;
  final String updatedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'label': label,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory CustomKnowledgeTopic.fromJson(Map<String, Object?> json) {
    return CustomKnowledgeTopic(
      id: '${json['id'] ?? ''}',
      label: '${json['label'] ?? ''}',
      createdAt: '${json['createdAt'] ?? ''}',
      updatedAt: '${json['updatedAt'] ?? ''}',
    );
  }
}

class CurriculumStoreState {
  const CurriculumStoreState({
    required this.version,
    required this.editions,
    required this.customTopics,
    required this.hiddenPaths,
  });

  final int version;
  final List<CurriculumEdition> editions;
  final List<CustomKnowledgeTopic> customTopics;
  final List<String> hiddenPaths;

  Map<String, Object?> toJson() => {
        'version': version,
        'editions': [for (final item in editions) item.toJson()],
        'customTopics': [for (final item in customTopics) item.toJson()],
        'hiddenPaths': hiddenPaths,
      };
}

class ResolvedStudentCurriculum {
  const ResolvedStudentCurriculum({
    required this.stage,
    required this.subject,
    required this.version,
    required this.versionMatched,
    this.editionId,
    this.missing = const [],
  });

  final CurriculumStage stage;
  final String subject;
  final String version;
  final String? editionId;
  final bool versionMatched;
  final List<String> missing;
}

const curriculumStageLabels = {
  CurriculumStage.junior: '初中',
  CurriculumStage.senior: '高中',
};
