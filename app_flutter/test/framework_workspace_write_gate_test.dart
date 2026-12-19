import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/account_session.dart';
import 'package:teacher_time_manager/app/workspace_access.dart';
import 'package:teacher_time_manager/app/workspace_write_gate.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

void main() {
  testWidgets('local writes use verified account and preserve read-only denial', (tester) async {
    var readOnly = false;
    bool? allowed;
    final access = LocalWorkspaceAccess(AccountSession(
      accountId: 'synthetic', client: CloudClient('https://example.com'),
      logout: () {}, hasVerifiedLogin: true), isReadOnly: () => readOnly);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        allowed = await ensureWorkspaceCanWrite(context: context, access: access);
      }, child: const Text('save')))));
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    expect(allowed, true);
    readOnly = true;
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    expect(find.text('当前资料处于只读保护状态'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(allowed, false);
  });
}
