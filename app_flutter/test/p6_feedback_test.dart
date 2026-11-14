import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/lesson_feedback_repository.dart';
import 'package:teacher_time_manager/domain/services/curriculum_service.dart';
import 'package:teacher_time_manager/domain/services/feedback_render.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('resolve junior stage from grade label', () {
    expect(
      resolveCurriculumStage(gradeLevel: 'junior_3', gradeLabel: '初三'),
      isNotNull,
    );
    expect(
      resolveCurriculumStage(gradeLevel: 'senior_1', gradeLabel: '高一')?.name,
      'senior',
    );
  });

  test('feedback render keeps parent-facing text', () {
    final text = renderFeedbackText(
      studentName: '李四',
      subject: '数学',
      fieldValues: {
        'classTime': '2026年8月15日 10:00–11:00',
        'topic': '二次函数',
        'keywords': '开口方向',
        'masteryPhrase': '掌握较好，主干清楚。',
        'homework': '练习册 P12',
        'nextLesson': '人教版 · 第一章 机械运动 · 运动的描述',
      },
      selectedVocab: const [],
      signature: '王老师',
      dateLabel: '2026-08-15',
    );
    expect(text, contains('李四家长您好，今天的《数学》反馈'));
    expect(text, contains('掌握较好'));
    expect(text, contains('运动的描述'));
    expect(text, isNot(contains('第一章')));
    expect(text, contains('【上课时间】\n2026年8月15日 10:00–11:00'));
    expect(text, contains('【上课内容】\n二次函数'));
    expect(text, contains('【课堂重点】'));
    expect(text, contains('开口方向'));
    expect(text, contains('【课后作业】\n练习册 P12。'));
    expect(text, contains('【下节预告】\n运动的描述'));
    expect(text, isNot(contains('【课堂表现】')));
  });

  test('feedback render merges group notes into sections', () {
    final text = renderFeedbackText(
      studentName: '李四',
      subject: '数学',
      fieldValues: {
        'performanceNote': '板书完整',
        'attitudeNote': '愿意订正',
        'suggestionNote': '每天练变式',
        'homework': '练习册 P12',
      },
      selectedVocab: const [],
    );
    expect(text, contains('板书完整'));
    expect(text, contains('愿意订正'));
    expect(text, contains('每天练变式'));
  });

  test('feedback render omits empty sections instead of blank headings', () {
    final text = renderFeedbackText(
      studentName: '李四',
      subject: '数学',
      fieldValues: const {
        'homework': '练习册 P12',
      },
      selectedVocab: const [],
    );
    expect(text, contains('【课后作业】'));
    expect(text, contains('练习册 P12'));
    expect(text, isNot(contains('【上课时间】')));
    expect(text, isNot(contains('【课堂表现】')));
    expect(text, isNot(contains('【课堂重点】')));
    expect(text, isNot(contains('【下节预告】')));
    expect(text, isNot(contains('空')));
  });

  test('curriculum seed loads and custom topic persists', () async {
    final seedFile = File('../app_flutter/assets/curriculum_seed.json');
    final seed = seedFile.existsSync()
        ? seedFile.readAsStringSync()
        : File('assets/curriculum_seed.json').readAsStringSync();
    final dir = await Directory.systemTemp.createTemp('ttm-cur-');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final service = CurriculumService(
      stateFile: File('${dir.path}/c.json'),
      seedJson: seed,
      nowIso: () => 't0',
    );
    final editions = service.listVisibleEditions();
    expect(editions, isNotEmpty);
    expect(editions.first.books, isNotEmpty);
    service.upsertCustomTopic('错题本');
    expect(service.load().customTopics.any((item) => item.label == '错题本'), isTrue);
  });

  test('feedback record upserts per session', () async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    final repoRoot = findRepoRoot();
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, scripts);
    final repo = LessonFeedbackRepository(db);
    expect(repo.listTemplates(), isNotEmpty);
    final record = repo.upsertRecord(
      sessionId: 'sess-1',
      classId: 'c1',
      studentName: '李四',
      fieldValues: {'topic': '力学'},
      selectedVocabIds: const [],
      generatedText: '正文',
      teacherSignature: '王老师',
      nowIso: 't0',
    );
    expect(repo.getBySession('sess-1')?.generatedText, '正文');
    repo.upsertRecord(
      sessionId: 'sess-1',
      classId: 'c1',
      studentName: '李四',
      fieldValues: {'topic': '光学'},
      selectedVocabIds: const [],
      generatedText: '更新',
      teacherSignature: '王老师',
      nowIso: 't1',
    );
    expect(repo.getBySession('sess-1')?.id, record.id);
    expect(repo.getBySession('sess-1')?.generatedText, '更新');
  });

  test('feedback vocab can be added renamed and deleted', () async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    final repoRoot = findRepoRoot();
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, scripts);
    final repo = LessonFeedbackRepository(db);
    final created = repo.upsertVocab(
      groupKey: 'performance',
      label: '  课堂专注  ',
      nowIso: 't0',
    );
    expect(created.label, '课堂专注');
    expect(created.groupKey, 'performance');
    expect(
      repo.listVocab().any((item) => item.id == created.id),
      isTrue,
    );
    final renamed = repo.upsertVocab(
      id: created.id,
      groupKey: 'performance',
      label: '跟课很紧',
      nowIso: 't1',
    );
    expect(renamed.id, created.id);
    expect(renamed.label, '跟课很紧');
    repo.deleteVocab(created.id);
    expect(
      repo.listVocab().any((item) => item.id == created.id),
      isFalse,
    );
  });
}
