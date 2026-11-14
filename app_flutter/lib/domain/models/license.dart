enum LicenseState {
  valid,
  grace,
  expired,
  missing,
  invalid,
  updateRequired,
  clockRollback,
}

class LicensePayloadView {
  const LicensePayloadView({
    required this.licenseId,
    required this.scopeType,
    required this.issuedTo,
    required this.schoolNote,
    required this.issuedAt,
    required this.expiresAt,
    required this.termMonths,
    required this.maxDevices,
    required this.deviceBinding,
    required this.edition,
    required this.notes,
    required this.features,
  });

  final String licenseId;
  final String scopeType;
  final String issuedTo;
  final String schoolNote;
  final String issuedAt;
  final String expiresAt;
  final int termMonths;
  final int maxDevices;
  final String deviceBinding;
  final String edition;
  final String notes;
  final List<String> features;
}

class LicenseStatus {
  const LicenseStatus({
    required this.state,
    required this.canEnterMain,
    required this.canWriteSchedule,
    required this.message,
    required this.license,
    required this.daysRemaining,
    required this.graceDaysRemaining,
    required this.deviceId,
    required this.deviceWarning,
    required this.packageVersion,
    required this.packageInstalledAt,
    required this.versionCheckConfigured,
    required this.contactHint,
  });

  final LicenseState state;
  final bool canEnterMain;
  final bool canWriteSchedule;
  final String message;
  final LicensePayloadView? license;
  final int daysRemaining;
  final int graceDaysRemaining;
  final String deviceId;
  final String? deviceWarning;
  final String packageVersion;
  final String packageInstalledAt;
  final bool versionCheckConfigured;
  final String contactHint;
}

String licenseStateLabel(LicenseState state) {
  return switch (state) {
    LicenseState.valid => '有效',
    LicenseState.grace => '宽限期',
    LicenseState.expired => '已过期',
    LicenseState.missing => '未激活',
    LicenseState.invalid => '无效',
    LicenseState.updateRequired => '需更新软件',
    LicenseState.clockRollback => '系统时间异常',
  };
}

String licenseScopeLabel(String scope) {
  return switch (scope) {
    'person' => '按人',
    'school' => '按校',
    'device' => '按设备',
    _ => scope.isEmpty ? '—' : scope,
  };
}

const licenseProductId = 'teacher-time-manager';
const licenseAppVersion = '0.2.30';
const licenseGraceDays = 7;
const licenseClockRollbackToleranceSecs = 24 * 3600;
const licensePrimaryKid = 'primary';
const licensePrimaryPublicKeyHex =
    '0385b89c82d540adac7d9b86447db72b78ae94d2a41dd947b0e7311a0602a929';
