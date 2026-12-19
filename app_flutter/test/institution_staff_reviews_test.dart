import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';
import 'package:teacher_time_manager/modules/tutoring/ui/review_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/institution_staff_review_repository.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_staff_reviews.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_reviews_page.dart';
import 'package:teacher_time_manager/app/routes.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';

class ReviewCloud extends CloudClient {
  ReviewCloud() : super('https://example.com');
  final List<Map<String, dynamic>> posts = [];
  final List<Map<String, dynamic>> applications = [];
  final paths = <String>[];
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    paths.add(path);
    if (method == 'GET' && path.contains('/comments')) {
      return {
        'rows': [
          {
            'id': 'comment-1',
            'content': '匿名评论',
            'parentId': null,
            'isMine': false
          }
        ],
        'total': 1
      };
    }
    if (method == 'POST') {
      posts.add({...payload!, 'path': path});
      if (path.endsWith('/likes')) {
        return {'liked': payload['liked'], 'likes': 1};
      }
      if (path == '/v1/review-staff') {
        applications.add({
          'id': 'candidate',
          'name': payload['name'],
          'status': 'pending',
          'note': ''
        });
      }
      return {'id': 'new', 'institutionId': 'shared-a', 'status': 'pending'};
    }
    if (path == '/v1/review-institutions') {
      return {
        'rows': [
          {'id': 'shared-a', 'name': '共享机构甲', 'count': 2, 'average': 4.5},
          {'id': 'shared-b', 'name': '共享机构乙', 'count': 0, 'average': null}
        ]
      };
    }
    return {
      'applications': applications,
      'summary': {'count': 1, 'average': 5.0},
      'distribution': [
        {'rating': 5, 'count': 1}
      ],
      'staff': [
        {'id': 'staff-1', 'name': '张老师', 'count': 1, 'average': 5.0},
        {'id': 'staff-2', 'name': '李明', 'count': 0, 'average': null}
      ],
      'rows': [
        {
          'id': 'review-1',
          'name': '张老师',
          'rating': 5,
          'comment': '其他用户的匿名评价',
          'day': '2026-10-11',
          'author': '匿名用户',
          'isMine': false
        }
      ]
    };
  }
}

void main() {
  late Database db;
  late InstitutionStaffReviewRepository repo;
  late String institutionId;
  setUp(() async {
    db = sqlite3.openInMemory();
    db.execute('PRAGMA foreign_keys=ON');
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    repo = InstitutionStaffReviewRepository(db);
    institutionId = db
        .select('SELECT id FROM salary_institutions LIMIT 1')
        .first['id'] as String;
  });
  tearDown(() => db.dispose());
  testWidgets(
      'builtin institutions are fixed and private lessons remain editable without reviews',
      (tester) async {
    final agenda = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final names = agenda.listSalaryInstitutions().map((i) => i.name);
    expect(names, containsAll(['文小星', '睿学']));
    for (final id in ['inst-default', 'inst-ruixue']) {
      agenda.deleteSalaryInstitution(id);
      expect(db.select('SELECT user_visible FROM salary_institutions WHERE id=?',[id]).single['user_visible'],0);
    }
    final private = agenda.upsertSalaryInstitution(
        name: '私课甲', gradeRates: [], nowIso: '2026-10-11');
    agenda.upsertSalaryInstitution(
        id: private.id, name: '私课乙', gradeRates: [], nowIso: '2026-10-11');
    expect(agenda.listSalaryInstitutions().any((i) => i.name == '私课乙'), true);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: InstitutionReviewsPage(database: db))));
    await tester.pumpAndSettle();
    expect(find.text('文小星'), findsOneWidget);
    expect(find.text('睿学'), findsOneWidget);
    expect(find.text('私课乙'), findsNothing);
    agenda.deleteSalaryInstitution(private.id);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'person cards search Chinese, pinyin and initials, and open a fixed-person review',
      (tester) async {
    final cloud = ReviewCloud();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: InstitutionReviewsPage(database: db, cloud: cloud))));
    await tester.pumpAndSettle();
    expect(find.text('张老师'), findsOneWidget);
    expect(find.text('李明'), findsOneWidget);
    expect(find.textContaining('暂无评分'), findsOneWidget);
    expect(
        tester
            .getSize(find
                .ancestor(of: find.text('张老师'), matching: find.byType(Card))
                .first)
            .width,
        lessThan(400));
    for (final query in ['张', 'zhanglaoshi', 'ZHANG LAOSHI', 'zls', 'lao']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('张老师'), findsOneWidget);
      expect(find.text('李明'), findsNothing);
    }
    await tester.enterText(find.byType(TextField), 'not-found');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配人员'), findsOneWidget);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('张老师'));
    await tester.pumpAndSettle();
    expect(find.text('高赞优先'), findsOneWidget);
    expect(find.textContaining('其他用户的匿名评价'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('写评价'));
    await tester.pumpAndSettle();
    expect(find.text('评价会匿名发布'), findsOneWidget);
    expect(find.text('上传图片'), findsOneWidget);
    expect(find.text('表情包'), findsOneWidget);
    expect(find.textContaining('点评中请勿'), findsNothing);
    expect(find.text('被评价人员姓名'), findsNothing);
    await tester.tap(find.text('10分'));
    await tester.enterText(find.widgetWithText(TextField, '文字点评（选填）'), '合作很好');
    await tester.tap(find.text('确认发布'));
    await tester.pumpAndSettle();
    expect(cloud.posts.single['name'], '张老师');
    expect(cloud.posts.single['staffId'], 'staff-1');
    expect(cloud.posts.single['rating'], 10);
    expect(cloud.posts.single['scoreScale'], 10);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'adding a person submits only a registration and waits for approval',
      (tester) async {
    final cloud = ReviewCloud();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: InstitutionReviewsPage(database: db, cloud: cloud))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加课程顾问'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '人员姓名'), '新顾问');
    expect(find.text('10分'), findsNothing);
    await tester.tap(find.text('提交审核'));
    await tester.pumpAndSettle();
    expect(cloud.posts.single['path'], '/v1/review-staff');
    expect(cloud.posts.single.containsKey('rating'), false);
    expect(find.text('新顾问 · 待审核'), findsOneWidget);
    expect(find.text('新顾问'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'inline review feed supports sort, likes and anonymous comment replies',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cloud = ReviewCloud();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: InstitutionReviewsPage(database: db, cloud: cloud))));
    await tester.pumpAndSettle();
    final card =
        find.ancestor(of: find.text('张老师'), matching: find.byType(Card)).first;
    expect(tester.getSize(card).width, lessThanOrEqualTo(250));
    await tester.tap(find.text('张老师'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最新优先').last);
    await tester.pumpAndSettle();
    expect(cloud.paths.last, contains('sort=latest'));
    await tester.tap(find.byIcon(Icons.thumb_up_outlined));
    await tester.pumpAndSettle();
    expect(cloud.posts.last['liked'], true);
    await tester.tap(find.text('展开评论 / 回复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('匿名用户：匿名评论'), findsOneWidget);
    await tester.tap(find.text('回复'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '匿名评论…'), '回复👍');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ReviewFeed),const Offset(0,-240));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发表评论'));
    await tester.pumpAndSettle();
    expect(cloud.posts.last['content'], '回复👍');
    expect(cloud.posts.last['parentId'], 'comment-1');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('independent review navigation and modules isolate roles',
      (tester) async {
    expect(
        AppSection.values[AppSection.tutoring.index + 1], AppSection.reviews);
    repo.save(
        institutionId: institutionId,
        name: '顾问甲',
        role: 'consultant',
        rating: 5,
        comment: '顾问记录');
    repo.save(
        institutionId: institutionId,
        name: '班主任乙',
        role: 'head_teacher',
        rating: 3,
        comment: '班主任记录');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: InstitutionReviewsPage(database: db))));
    await tester.pumpAndSettle();
    expect(find.text('顾问记录'), findsOneWidget);
    expect(find.text('班主任记录'), findsNothing);
    expect(find.text('评价课程顾问'), findsOneWidget);
    await tester.tap(find.text('班主任').first);
    await tester.pumpAndSettle();
    expect(find.text('班主任记录'), findsOneWidget);
    expect(find.text('顾问记录'), findsNothing);
    expect(find.text('评价班主任'), findsOneWidget);
    await tester.tap(find.text('评价班主任'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(DropdownButtonFormField<String>)),
        findsNothing);
    await tester.enterText(find.byType(TextField).first, '班主任丙');
    await tester.tap(find.byTooltip('5星'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存评价'));
    await tester.pumpAndSettle();
    expect(
        repo
            .list(institutionId)
            .where((r) => r['staff_name'] == '班主任丙')
            .single['role'],
        'head_teacher');
    await tester.pumpWidget(const SizedBox());
  });
  void save(
          {String? id,
          int rating = 5,
          String role = 'consultant',
          String? institution,
          String name = '张老师'}) =>
      repo.save(
          id: id,
          institutionId: institution ?? institutionId,
          name: name,
          role: role,
          rating: rating,
          comment: '沟通及时，排课配合好');
  test(
      'review CRUD, validation, institution isolation, read-only and sync round trip',
      () async {
    save();
    final original = repo.list(institutionId).single;
    final id = original['id'] as String;
    save(id: id, rating: 3, role: 'head_teacher');
    expect(repo.list(institutionId).single['rating'], 3);
    expect(
        repo.list(institutionId).single['created_at'], original['created_at']);
    expect(() => save(rating: 0), throwsA(isA<AppException>()));
    expect(() => save(name: ' '), throwsA(isA<AppException>()));
    expect(() => save(role: 'other'), throwsA(isA<AppException>()));
    expect(() => save(institution: 'missing'), throwsA(isA<AppException>()));
    repo.delete(id, 'other');
    expect(repo.list(institutionId), hasLength(1));
    db.execute('PRAGMA query_only=1');
    expect(() => save(), throwsA(isA<AppException>()));
    expect(() => repo.delete(id, institutionId), throwsA(isA<AppException>()));
    db.execute('PRAGMA query_only=0');
    final directory = await Directory.systemTemp.createTemp('staff-review-');
    try {
      final packs = DataPackService(db);
      final path = '${directory.path}/reviews.json';
      packs.exportToPath(path, const DataPackExportOptions());
      repo.delete(id, institutionId);
      expect(repo.list(institutionId), isEmpty);
      packs.importFromPath(path);
      expect(repo.list(institutionId).single['rating'], 3);
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await directory.delete(recursive: true);
    }
    db.execute('DELETE FROM salary_institutions WHERE id=?', [institutionId]);
    expect(repo.list(institutionId), isEmpty);
  });
  testWidgets(
      'create review with stars and show summary; read-only hides mutations',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showInstitutionStaffReviews(
                        context, db, institutionId, '测试机构'),
                    child: const Text('人员评价'))))));
    await tester.tap(find.text('人员评价'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新增评价'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '李顾问');
    await tester.tap(find.byTooltip('4星'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '沟通很好');
    await tester.tap(find.text('保存评价'));
    await tester.pumpAndSettle();
    expect(repo.list(institutionId).single['rating'], 4);
    expect(find.text('沟通很好'), findsOneWidget);
    expect(find.textContaining('平均 4.0星'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    db.execute('PRAGMA query_only=1');
    await tester.tap(find.text('人员评价'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('修改评价'), findsNothing);
    expect(find.byTooltip('删除评价'), findsNothing);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '新增评价'))
            .onPressed,
        isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
