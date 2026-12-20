import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

/// 同步无进展预算。与协议用于校验请求不变的摘要严格分开。
class SyncProgressGuard {
  SyncProgressGuard(this.db);
  final Database db;

  static const consecutiveLimit = 5;
  static const batchRetryLimit = 8;
  static const windowLimit = 20;
  static const window = Duration(seconds: 60);

  bool get _readonly {
    try {
      return db.select('PRAGMA query_only').first.values.first == 1;
    } catch (_) {
      return false;
    }
  }

  bool get _ready {
    try {
      return db
          .select(
              "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_pause'")
          .isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void install() {
    if (_readonly) return;
    db.execute('''
      CREATE TABLE IF NOT EXISTS sync_pause(
        id INTEGER PRIMARY KEY CHECK(id=1),
        paused INTEGER NOT NULL DEFAULT 0,
        reason TEXT,
        fingerprint TEXT,
        consecutive INTEGER NOT NULL DEFAULT 0,
        batch_retries INTEGER NOT NULL DEFAULT 0,
        window_started INTEGER,
        window_count INTEGER NOT NULL DEFAULT 0,
        generation TEXT,
        updated_at TEXT
      )
    ''');
    db.execute('INSERT OR IGNORE INTO sync_pause(id) VALUES(1)');
    if (!db.select('PRAGMA table_info(sync_pause)').any((row) => row['name'] == 'blocked_keys')) {
      db.execute('ALTER TABLE sync_pause ADD COLUMN blocked_keys TEXT');
    }
    if (!db.select('PRAGMA table_info(sync_pause)').any((row) => row['name'] == 'reason_key')) {
      db.execute('ALTER TABLE sync_pause ADD COLUMN reason_key TEXT');
    }
  }

  Map<String, Object?> get state {
    if (!_ready) {
      return const {
        'paused': 0,
        'reason': null,
        'fingerprint': null,
        'consecutive': 0,
        'batch_retries': 0,
      };
    }
    final rows = db.select('SELECT * FROM sync_pause WHERE id=1');
    if (rows.isEmpty) {
      return const {
        'paused': 0,
        'reason': null,
        'fingerprint': null,
        'consecutive': 0,
        'batch_retries': 0,
      };
    }
    return Map<String, Object?>.from(rows.single);
  }

  bool get paused => (state['paused'] as int? ?? 0) != 0;
  String? get reason => state['reason'] as String?;

  String fingerprint({
    required Iterable<String> recordIds,
    required Iterable<String> businessValues,
    required Iterable<String> remoteVersions,
    required Iterable<String> conflictTypes,
  }) {
    final payload = jsonEncode({
      'records': [...recordIds]..sort(),
      'values': [...businessValues]..sort(),
      'versions': [...remoteVersions]..sort(),
      'conflicts': [...conflictTypes]..sort(),
    });
    return sha256.convert(utf8.encode(payload)).toString();
  }

  /// 记录一次上传结果。有进展则清连续计数；预算耗尽则暂停。
  bool noteAttempt({
    required String fingerprint,
    required bool progressed,
    required String? generation,
    DateTime? now,
    String? reason,
    String? blockedKeys,
  }) {
    if (_readonly) return !paused;
    install();
    final at = now ?? DateTime.now().toUtc();
    final current = state;
    if ((current['paused'] as int? ?? 0) != 0) return false;
    var consecutive = current['consecutive'] as int? ?? 0;
    var batchRetries = current['batch_retries'] as int? ?? 0;
    var windowCount = current['window_count'] as int? ?? 0;
    var windowStarted = current['window_started'] as int?;
    final previous = current['fingerprint'] as String?;
    final previousReason = current['reason_key'] as String?;
    final reasonKey = reason ?? previousReason;
    if (progressed) {
      consecutive = 0;
      batchRetries = 0;
      windowCount = 0;
      windowStarted = at.millisecondsSinceEpoch;
    } else if (reasonKey != null && previousReason != null && reasonKey != previousReason) {
      consecutive = 1;
      batchRetries = 1;
    } else if (previous != fingerprint) {
      consecutive = 1;
      batchRetries++;
    } else {
      consecutive++;
      batchRetries++;
    }
    final started = windowStarted ?? at.millisecondsSinceEpoch;
    if (at.millisecondsSinceEpoch - started > window.inMilliseconds) {
      windowStarted = at.millisecondsSinceEpoch;
      windowCount = 1;
    } else {
      windowStarted = started;
      windowCount++;
    }
    final exhausted = consecutive >= consecutiveLimit ||
        batchRetries >= batchRetryLimit ||
        windowCount >= windowLimit;
    db.execute(
      '''UPDATE sync_pause SET paused=?, reason=?, fingerprint=?, consecutive=?,
         batch_retries=?, window_started=?, window_count=?, generation=?, updated_at=?,
         reason_key=?, blocked_keys=?
         WHERE id=1''',
      [
        exhausted ? 1 : 0,
        exhausted ? (reason ?? 'no_progress') : null,
        fingerprint,
        consecutive,
        batchRetries,
        windowStarted,
        windowCount,
        generation,
        at.toIso8601String(),
        reasonKey,
        blockedKeys ?? current['blocked_keys'],
      ],
    );
    return !exhausted;
  }

  void pause(String reason, {String? generation, String? blockedKeys}) {
    if (_readonly) return;
    install();
    db.execute(
      '''UPDATE sync_pause SET paused=1, reason=?, generation=?, updated_at=?,
         reason_key=?, blocked_keys=? WHERE id=1''',
      [
        reason,
        generation,
        DateTime.now().toUtc().toIso8601String(),
        reason,
        blockedKeys ?? state['blocked_keys'],
      ],
    );
  }

  /// 仅相关远端版本、有效本地输入或用户解决后恢复。普通刷新不解除。
  void resumeIfProgress({
    required String fingerprint,
    required bool userResolved,
    bool relevant = true,
  }) {
    if (_readonly) return;
    install();
    if (!paused) return;
    final previous = state['fingerprint'] as String?;
    if (!userResolved && (previous == fingerprint || !relevant)) return;
    db.execute(
      '''UPDATE sync_pause SET paused=0, reason=NULL, consecutive=0,
         batch_retries=0, window_count=0, fingerprint=?, updated_at=? WHERE id=1''',
      [fingerprint, DateTime.now().toUtc().toIso8601String()],
    );
  }

  /// 获授权的基准替换完成后，旧 generation 的暂停不再约束新基准。
  void retirePause() {
    if (_readonly) return;
    install();
    db.execute(
      '''UPDATE sync_pause SET paused=0, reason=NULL, consecutive=0,
         batch_retries=0, window_count=0, fingerprint=NULL, generation=NULL,
         reason_key=NULL, blocked_keys=NULL, updated_at=? WHERE id=1''',
      [DateTime.now().toUtc().toIso8601String()],
    );
  }
}
