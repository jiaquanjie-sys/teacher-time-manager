import 'dart:convert';
import 'dart:io';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/curriculum.dart';

const curriculumStateVersion = 2;

class CurriculumService {
  CurriculumService({
    required this.stateFile,
    required this.seedJson,
    this.readState,
    this.persistState,
    String Function()? nowIso,
  }) : nowIso = nowIso ?? (() => DateTime.now().toUtc().toIso8601String());

  final File stateFile;
  final String seedJson;
  final String? Function()? readState;
  final void Function(String)? persistState;
  final String Function() nowIso;

  CurriculumStoreState load() {
    final fresh = _defaultState();
    final stored=readState?.call();
    if(stored!=null) {
      try {return _normalize(Map<String,Object?>.from(jsonDecode(stored) as Map),fresh);} catch (_) {return fresh;}
    }
    if (!stateFile.existsSync()) {
      save(fresh);
      return fresh;
    }
    try {
      final decoded = jsonDecode(stateFile.readAsStringSync());
      if (decoded is! Map) return fresh;
      return _normalize(decoded.cast<String, Object?>(), fresh);
    } catch (_) {
      return fresh;
    }
  }

  void save(CurriculumStoreState state) {
    final encoded=const JsonEncoder.withIndent('  ').convert(state.toJson());
    persistState?.call(encoded);
    stateFile.parent.createSync(recursive: true);
    stateFile.writeAsStringSync(
      encoded,
    );
  }

  CurriculumStoreState resetToSeed({bool keepCustomTopics = true}) {
    final current = load();
    final next = _defaultState();
    final resolved = keepCustomTopics
        ? CurriculumStoreState(
            version: curriculumStateVersion,
            editions: next.editions,
            customTopics: current.customTopics,
            hiddenPaths: const [],
          )
        : next;
    save(resolved);
    return resolved;
  }

  List<CurriculumEdition> listVisibleEditions([CurriculumStoreState? state]) {
    final current = state ?? load();
    final hidden = current.hiddenPaths.toSet();
    return [
      for (final edition in current.editions)
        CurriculumEdition(
          id: edition.id,
          stage: edition.stage,
          subject: edition.subject,
          version: edition.version,
          books: [
            for (final book in edition.books)
              CurriculumBook(
                id: book.id,
                name: book.name,
                chapters: [
                  for (final chapter in book.chapters)
                    if (!hidden
                        .contains('${edition.id}/${book.id}/${chapter.id}'))
                      CurriculumChapter(
                        id: chapter.id,
                        title: chapter.title,
                        sections: [
                          for (final section in chapter.sections)
                            if (!hidden.contains(
                              '${edition.id}/${book.id}/${chapter.id}/section:$section',
                            ))
                              section,
                        ],
                      ),
                ],
              ),
          ].where((book) => book.chapters.isNotEmpty).toList(),
        ),
    ].where((edition) => edition.books.isNotEmpty).toList();
  }

  List<String> listSubjects(CurriculumStage stage) {
    return {
      for (final edition in listVisibleEditions())
        if (edition.stage == stage) edition.subject,
    }.toList();
  }

  List<String> listVersions(CurriculumStage stage, String subject) {
    return {
      for (final edition in listVisibleEditions())
        if (edition.stage == stage && edition.subject == subject)
          edition.version,
    }.toList();
  }

  CurriculumEdition? findEdition(
    CurriculumStage stage,
    String subject,
    String version,
  ) {
    for (final edition in listVisibleEditions()) {
      if (edition.stage == stage &&
          edition.subject == subject &&
          edition.version == version) {
        return edition;
      }
    }
    return null;
  }

  CurriculumEdition? findEditionById(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return null;
    for (final edition in listVisibleEditions()) {
      if (edition.id == trimmed) return edition;
    }
    return null;
  }

  CustomKnowledgeTopic upsertCustomTopic(String label, {String? id}) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) throw const AppException('专题名称不能为空');
    final state = load();
    final stamp = nowIso();
    if (id != null) {
      final index = state.customTopics.indexWhere((item) => item.id == id);
      if (index < 0) throw const AppException('专题不存在');
      final nextTopics = [...state.customTopics];
      nextTopics[index] = CustomKnowledgeTopic(
        id: id,
        label: trimmed,
        createdAt: nextTopics[index].createdAt,
        updatedAt: stamp,
      );
      save(
        CurriculumStoreState(
          version: curriculumStateVersion,
          editions: state.editions,
          customTopics: nextTopics,
          hiddenPaths: state.hiddenPaths,
        ),
      );
      return nextTopics[index];
    }
    final topic = CustomKnowledgeTopic(
      id: 'custom-topic-${DateTime.now().millisecondsSinceEpoch}',
      label: trimmed,
      createdAt: stamp,
      updatedAt: stamp,
    );
    save(
      CurriculumStoreState(
        version: curriculumStateVersion,
        editions: state.editions,
        customTopics: [...state.customTopics, topic],
        hiddenPaths: state.hiddenPaths,
      ),
    );
    return topic;
  }

  void deleteCustomTopic(String id) {
    final state = load();
    save(
      CurriculumStoreState(
        version: curriculumStateVersion,
        editions: state.editions,
        customTopics: [
          for (final item in state.customTopics)
            if (item.id != id) item,
        ],
        hiddenPaths: state.hiddenPaths,
      ),
    );
  }

  void addChapter({
    required String editionId,
    required String bookId,
    required String title,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) throw const AppException('章节标题不能为空');
    final state = load();
    final editions = [
      for (final edition in state.editions)
        if (edition.id != editionId)
          edition
        else
          CurriculumEdition(
            id: edition.id,
            stage: edition.stage,
            subject: edition.subject,
            version: edition.version,
            books: [
              for (final book in edition.books)
                if (book.id != bookId)
                  book
                else
                  CurriculumBook(
                    id: book.id,
                    name: book.name,
                    chapters: [
                      ...book.chapters,
                      CurriculumChapter(
                        id: '${book.id}-c${DateTime.now().millisecondsSinceEpoch}',
                        title: trimmed,
                      ),
                    ],
                  ),
            ],
          ),
    ];
    if (identical(editions, state.editions) ||
        !state.editions.any((item) => item.id == editionId)) {
      throw const AppException('教材版本不存在');
    }
    if (!state.editions
        .firstWhere((item) => item.id == editionId)
        .books
        .any((item) => item.id == bookId)) {
      throw const AppException('册次不存在');
    }
    save(
      CurriculumStoreState(
        version: curriculumStateVersion,
        editions: editions,
        customTopics: state.customTopics,
        hiddenPaths: state.hiddenPaths,
      ),
    );
  }

  void hidePath(String path) {
    final state = load();
    if (state.hiddenPaths.contains(path)) return;
    save(
      CurriculumStoreState(
        version: curriculumStateVersion,
        editions: state.editions,
        customTopics: state.customTopics,
        hiddenPaths: [...state.hiddenPaths, path],
      ),
    );
  }

  CurriculumEdition addUserEdition({
    required CurriculumStage stage,
    required String subject,
    required String version,
    required String bookName,
  }) {
    final trimmedSubject = subject.trim();
    final trimmedVersion = version.trim();
    final trimmedBook = bookName.trim();
    if (trimmedSubject.isEmpty ||
        trimmedVersion.isEmpty ||
        trimmedBook.isEmpty) {
      throw const AppException('学段科目版本与册次均不能为空');
    }
    final state = load();
    final id = 'user-${stage.name}-${DateTime.now().millisecondsSinceEpoch}';
    final edition = CurriculumEdition(
      id: id,
      stage: stage,
      subject: trimmedSubject,
      version: trimmedVersion,
      books: [
        CurriculumBook(id: '$id-b1', name: trimmedBook),
      ],
    );
    save(
      CurriculumStoreState(
        version: curriculumStateVersion,
        editions: [...state.editions, edition],
        customTopics: state.customTopics,
        hiddenPaths: state.hiddenPaths,
      ),
    );
    return edition;
  }

  CurriculumStoreState _defaultState() {
    final decoded = jsonDecode(seedJson);
    if (decoded is! Map) {
      throw const FormatException('curriculum seed is not an object');
    }
    final parsed = decoded.cast<String, Object?>();
    final editionsRaw = parsed['editions'];
    final topicsRaw = parsed['defaultCustomTopics'];
    final stamp = nowIso();
    return CurriculumStoreState(
      version: curriculumStateVersion,
      editions: [
        if (editionsRaw is List)
          for (final item in editionsRaw)
            if (item is Map)
              CurriculumEdition.fromJson(item.cast<String, Object?>()),
      ],
      customTopics: [
        if (topicsRaw is List)
          for (final item in topicsRaw)
            if (item is Map)
              CustomKnowledgeTopic(
                id: '${item['id']}',
                label: '${item['label']}',
                createdAt: stamp,
                updatedAt: stamp,
              ),
      ],
      hiddenPaths: const [],
    );
  }

  CurriculumStoreState _normalize(
    Map<String, Object?> raw,
    CurriculumStoreState fallback,
  ) {
    final editionsRaw = raw['editions'];
    final stored = editionsRaw is List
        ? [
            for (final item in editionsRaw)
              if (item is Map)
                CurriculumEdition.fromJson(item.cast<String, Object?>()),
          ]
        : <CurriculumEdition>[];
    final byId = {for (final item in stored) item.id: item};
    for (final seed in fallback.editions) {
      byId.putIfAbsent(seed.id, () => seed);
    }
    final topicsRaw = raw['customTopics'];
    final hiddenRaw = raw['hiddenPaths'];
    return CurriculumStoreState(
      version: curriculumStateVersion,
      editions: stored.isEmpty ? fallback.editions : [...byId.values],
      customTopics: topicsRaw is List
          ? [
              for (final item in topicsRaw)
                if (item is Map)
                  CustomKnowledgeTopic.fromJson(item.cast<String, Object?>()),
            ]
          : fallback.customTopics,
      hiddenPaths: hiddenRaw is List
          ? [for (final item in hiddenRaw) '$item']
          : const [],
    );
  }
}

String normalizeCurriculumToken(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r'[（(].*$'), '')
      .replaceAll('新教材', '');
}

CurriculumStage? resolveCurriculumStage({
  String? gradeLevel,
  String? gradeLabel,
}) {
  final level = (gradeLevel ?? '').trim();
  final label = (gradeLabel ?? '').trim();
  final blob = '$level $label';
  if (blob.trim().isEmpty) return null;
  if (level.startsWith('senior') ||
      RegExp(r'高[一二三中]').hasMatch(blob) ||
      RegExp(r'(^|[^a-z])senior([^a-z]|$)', caseSensitive: false)
          .hasMatch(blob)) {
    return CurriculumStage.senior;
  }
  if (level == 'junior_high' ||
      level.startsWith('junior') ||
      RegExp(r'初[一二三中]').hasMatch(blob) ||
      blob.contains('初中')) {
    return CurriculumStage.junior;
  }
  if (label.contains('高') || level.contains('高')) return CurriculumStage.senior;
  if (label.contains('初') || level.contains('初')) return CurriculumStage.junior;
  return null;
}

ResolvedStudentCurriculum? resolveStudentCurriculum({
  required CurriculumService curriculum,
  String? subject,
  String? gradeLevel,
  String? gradeLabel,
  String? textbookVersion,
  String? textbookEditionId,
}) {
  final subjectRaw = (subject ?? '').trim();
  final textbookRaw = (textbookVersion ?? '').trim();
  final editionIdRaw = (textbookEditionId ?? '').trim();
  if (editionIdRaw.isNotEmpty) {
    final byId = curriculum.findEditionById(editionIdRaw);
    if (byId != null) {
      return ResolvedStudentCurriculum(
        stage: byId.stage,
        subject: byId.subject,
        version: byId.version,
        editionId: byId.id,
        versionMatched: true,
      );
    }
  }
  final stage = resolveCurriculumStage(
    gradeLevel: gradeLevel,
    gradeLabel: gradeLabel,
  );
  final missing = <String>[
    if (subjectRaw.isEmpty) 'subject',
    if (stage == null) 'grade',
    if (textbookRaw.isEmpty && editionIdRaw.isEmpty) 'textbookVersion',
  ];
  if (subjectRaw.isEmpty || stage == null) return null;
  final subjects = curriculum.listSubjects(stage);
  var matchedSubject = subjectRaw;
  for (final item in subjects) {
    if (item == subjectRaw) {
      matchedSubject = item;
      break;
    }
    final n = normalizeCurriculumToken(item);
    final raw = normalizeCurriculumToken(subjectRaw);
    if (n == raw || n.contains(raw) || raw.contains(n)) {
      matchedSubject = item;
      break;
    }
  }
  final versions = curriculum.listVersions(stage, matchedSubject);
  var version = textbookRaw;
  var matched = false;
  if (versions.isNotEmpty) {
    if (versions.contains(textbookRaw)) {
      version = textbookRaw;
      matched = true;
    } else if (textbookRaw.isEmpty) {
      version = versions.first;
    } else {
      String? fuzzy;
      final raw = normalizeCurriculumToken(textbookRaw);
      for (final item in versions) {
        final n = normalizeCurriculumToken(item);
        if (n == raw ||
            raw.startsWith(n) ||
            n.startsWith(raw) ||
            raw.contains(n) ||
            n.contains(raw)) {
          fuzzy = item;
          break;
        }
      }
      version = fuzzy ?? versions.first;
      matched = fuzzy != null;
    }
  }
  final edition = curriculum.findEdition(stage, matchedSubject, version);
  return ResolvedStudentCurriculum(
    stage: stage,
    subject: matchedSubject,
    version: version,
    editionId: edition?.id,
    versionMatched: matched && textbookRaw.isNotEmpty,
    missing: missing,
  );
}

String formatKnowledgeLabel({
  String? subject,
  String? book,
  String? chapter,
  String? section,
}) {
  return [
    subject,
    book,
    chapter,
    section,
  ]
      .map((item) => item?.trim())
      .where((item) => item != null && item.isNotEmpty)
      .join(' · ');
}

String simplifyKnowledgeForParent(String label) {
  final parts = label
      .split(RegExp(r'[·・]'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
  var last = parts.isEmpty ? label.trim() : parts.last;
  last = last.replaceFirst(RegExp(r'^第[一二三四五六七八九十百零\d]+章\s*'), '');
  return last.trim();
}
