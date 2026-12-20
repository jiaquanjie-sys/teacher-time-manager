/// 同步准入结果。所有上传入口共用这一判定，不各自拼 mayPush。
enum SyncAdmission { send, pullOnly, waitUntil, needsUser, queryReceipt }

class SyncContext {
  const SyncContext({
    required this.replaceAccepted,
    required this.entitled,
    required this.offline,
    required this.updateReadOnly,
    required this.canWrite,
    required this.holdReadOnly,
    required this.hasConflicts,
    required this.uploadPaused,
    this.pauseReason,
    this.manualProbe = false,
    this.hasUploadableWork = false,
  });

  final bool replaceAccepted;
  final bool entitled;
  final bool offline;
  final bool updateReadOnly;
  final bool canWrite;
  final bool holdReadOnly;
  final bool hasConflicts;
  final bool uploadPaused;
  final String? pauseReason;
  final bool manualProbe;
  final bool hasUploadableWork;

  SyncContext copyWith({
    bool? replaceAccepted,
    bool? entitled,
    bool? offline,
    bool? updateReadOnly,
    bool? canWrite,
    bool? holdReadOnly,
    bool? hasConflicts,
    bool? uploadPaused,
    String? pauseReason,
    bool? manualProbe,
    bool? hasUploadableWork,
  }) =>
      SyncContext(
        replaceAccepted: replaceAccepted ?? this.replaceAccepted,
        entitled: entitled ?? this.entitled,
        offline: offline ?? this.offline,
        updateReadOnly: updateReadOnly ?? this.updateReadOnly,
        canWrite: canWrite ?? this.canWrite,
        holdReadOnly: holdReadOnly ?? this.holdReadOnly,
        hasConflicts: hasConflicts ?? this.hasConflicts,
        uploadPaused: uploadPaused ?? this.uploadPaused,
        pauseReason: pauseReason ?? this.pauseReason,
        manualProbe: manualProbe ?? this.manualProbe,
        hasUploadableWork: hasUploadableWork ?? this.hasUploadableWork,
      );
}

class SyncDecision {
  const SyncDecision(this.admission, this.reason);
  final SyncAdmission admission;
  final String reason;
  bool get mayPush => admission == SyncAdmission.send;
}

SyncDecision evaluateSync(SyncContext context) {
  if (!context.replaceAccepted) {
    return const SyncDecision(SyncAdmission.pullOnly, 'replace_pending');
  }
  if (context.offline) {
    return const SyncDecision(SyncAdmission.waitUntil, 'offline');
  }
  if (!context.entitled || context.updateReadOnly) {
    return const SyncDecision(SyncAdmission.pullOnly, 'read_only');
  }
  final writable = context.holdReadOnly
      ? (context.entitled && !context.offline && !context.updateReadOnly)
      : context.canWrite;
  if (!writable) {
    return const SyncDecision(SyncAdmission.pullOnly, 'read_only');
  }
  final systemicPause = context.uploadPaused &&
      (context.pauseReason == 'operation_reused' ||
          context.pauseReason == 'no_progress' ||
          context.pauseReason == null);
  if (systemicPause && !context.manualProbe) {
    return SyncDecision(SyncAdmission.pullOnly, context.pauseReason ?? 'paused');
  }
  if (context.hasUploadableWork) {
    return const SyncDecision(SyncAdmission.send, 'ready');
  }
  if (context.hasConflicts) {
    return const SyncDecision(SyncAdmission.needsUser, 'conflicts');
  }
  if (context.uploadPaused && !context.manualProbe) {
    return SyncDecision(SyncAdmission.pullOnly, context.pauseReason ?? 'paused');
  }
  return const SyncDecision(SyncAdmission.send, 'ready');
}
