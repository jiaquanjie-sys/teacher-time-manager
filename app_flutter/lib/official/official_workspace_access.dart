import '../app/workspace_access.dart';
import '../domain/services/license_service.dart';

class OfficialWorkspaceAccess implements WorkspaceAccess {
  const OfficialWorkspaceAccess(this.license);
  final LicenseService license;
  @override
  bool get canWrite => license.getStatus().canWriteSchedule;
  @override
  String? get denialMessage => canWrite ? null : license.getStatus().message;
  @override
  void assertCanWrite() => license.assertCanWriteSchedule();
}
