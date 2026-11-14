import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/app/error_page.dart';
import 'package:teacher_time_manager/app/routes.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/modules/home/ui/placeholder_page.dart';

void main() {
  testWidgets('error page shows db path and message', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BootstrapErrorPage(
          failure: BootstrapFailure(
            message: '无法读取迁移脚本',
            dataDir: r'C:\Users\demo\Documents\TeacherTimeManager',
            dbPath: r'C:\Users\demo\Documents\TeacherTimeManager\data.db',
          ),
        ),
      ),
    );

    expect(find.text('无法打开数据库'), findsOneWidget);
    expect(find.text('无法读取迁移脚本'), findsOneWidget);
    expect(
      find.textContaining(r'C:\Users\demo\Documents\TeacherTimeManager\data.db'),
      findsOneWidget,
    );
  });

  testWidgets('placeholder shows section title', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ModulePlaceholderPage(section: AppSection.home),
      ),
    );
    expect(find.text('首页'), findsOneWidget);
    expect(find.textContaining('周/月安排'), findsOneWidget);
  });
}
