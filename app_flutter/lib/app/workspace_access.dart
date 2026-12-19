import 'account_session.dart';

abstract interface class WorkspaceAccess {
  bool get canWrite;
  String? get denialMessage;
  void assertCanWrite();
}

class LocalWorkspaceAccess implements WorkspaceAccess {
  const LocalWorkspaceAccess(this.account, {required this.isReadOnly});
  final AccountSession account;
  final bool Function() isReadOnly;
  @override
  bool get canWrite => account.hasVerifiedLogin && !isReadOnly();
  @override
  String? get denialMessage => !account.hasVerifiedLogin
      ? '请先完成首次联网登录' : isReadOnly() ? '当前资料处于只读保护状态' : null;
  @override
  void assertCanWrite() {
    final denial = denialMessage;
    if (denial != null) throw StateError(denial);
  }
}
