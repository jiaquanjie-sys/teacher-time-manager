import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'update_version.dart';

/// 诊断摘要与协议幂等摘要分开。只保留匿名关联标识。
String diagnosticCorrelationId(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  return sha256.convert(utf8.encode(raw)).toString().substring(0, 16);
}

class WorkspaceDiagnostics {
  WorkspaceDiagnostics(this.directory);
  final String directory;
  final List<Map<String, Object?>> _queue = [];
  final Map<String, _RateWindow> _rates = {};
  Timer? _timer;
  bool _writing = false;
  int dropped = 0;
  static final _instances = Expando<WorkspaceDiagnostics>();
  static WorkspaceDiagnostics attach(Database db, String directory) =>
      _instances[db] ??= WorkspaceDiagnostics(directory);
  static WorkspaceDiagnostics? of(Database db) => _instances[db];

  static const _highFrequency = {
    'page.refresh',
    'salary.compute',
    'sync.dispatch',
    'sync.conflict',
    'event.loop',
  };

  void event(
    String name, {
    String? page,
    String? operation,
    String? operationId,
    int? count,
    int? status,
    int? milliseconds,
    int? bytes,
    int? pages,
    String? reason,
    String? outcome,
    int? waiters,
    int? queue,
    int? budget,
    int? droppedCount,
    int? conflicts,
    String? codes,
  }) {
    if (_highFrequency.contains(name) && !_allow(name)) {
      dropped++;
      return;
    }
    if (_queue.length >= 200) {
      dropped++;
      return;
    }
    _queue.add({
      'time': DateTime.now().toUtc().toIso8601String(),
      'build': updateBuild,
      'event': name,
      if (page != null) 'page': page,
      if (operation != null) 'operation': operation,
      if (operationId != null) 'operationId': diagnosticCorrelationId(operationId),
      if (count != null) 'count': count,
      if (status != null) 'status': status,
      if (milliseconds != null) 'durationMs': milliseconds,
      if (bytes != null) 'bytes': bytes,
      if (pages != null) 'pages': pages,
      if (reason != null) 'reason': reason,
      if (outcome != null) 'outcome': outcome,
      if (waiters != null) 'waiters': waiters,
      if (queue != null) 'queue': queue,
      if (budget != null) 'budget': budget,
      if (conflicts != null) 'conflicts': conflicts,
      if (codes != null) 'codes': codes,
      if (droppedCount != null || dropped > 0) 'dropped': droppedCount ?? dropped,
    });
    _timer ??= Timer(const Duration(seconds: 1), () {
      _timer = null;
      unawaited(flush());
    });
  }

  bool _allow(String name) {
    final now = DateTime.now();
    final window = _rates.putIfAbsent(name, _RateWindow.new);
    if (now.difference(window.started) > const Duration(seconds: 10)) {
      window.started = now;
      window.count = 0;
    }
    window.count++;
    return window.count <= 40;
  }

  Future<void> flush() async {
    if (_writing || _queue.isEmpty) return;
    _writing = true;
    final entries = List.of(_queue);
    _queue.clear();
    try {
      final dir = Directory('$directory/diagnostics');
      dir.createSync(recursive: true);
      final file = File('${dir.path}/runtime.jsonl');
      if (file.existsSync()) {
        final oversize = file.lengthSync() > 20 * 1024 * 1024;
        final expired =
            DateTime.now().difference(file.lastModifiedSync()) > const Duration(days: 30);
        if (oversize || expired) {
          final old = File('${dir.path}/runtime.previous.jsonl');
          if (old.existsSync()) old.deleteSync();
          file.renameSync(old.path);
        }
      }
      file.writeAsStringSync(
          '${entries.map(jsonEncode).join('\n')}\n',
          mode: FileMode.append);
    } catch (_) {
      /* Diagnostics must never interrupt business work. */
    } finally {
      _writing = false;
    }
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    unawaited(flush());
  }
}

class _RateWindow {
  DateTime started = DateTime.now();
  int count = 0;
}

/// 一次记课或取消记课的分段耗时。同一次操作共用 operationId。
class LessonTrace {
  LessonTrace(this.db)
      : id = DateTime.now().microsecondsSinceEpoch.toString(),
        _watch = Stopwatch()..start();

  final Database db;
  final String id;
  final Stopwatch _watch;
  var _last = 0;

  void mark(String phase, {int? count}) {
    final now = _watch.elapsedMilliseconds;
    WorkspaceDiagnostics.of(db)?.event(
      'lesson.action',
      operation: phase,
      operationId: id,
      milliseconds: now - _last,
      count: count,
    );
    _last = now;
  }
}
