import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'update_version.dart';

class WorkspaceDiagnostics {
  WorkspaceDiagnostics(this.directory);
  final String directory;
  final List<Map<String,Object?>> _queue=[];
  Timer? _timer;
  bool _writing=false;
  static final _instances=Expando<WorkspaceDiagnostics>();
  static WorkspaceDiagnostics attach(Database db,String directory)=>_instances[db]??=WorkspaceDiagnostics(directory);
  static WorkspaceDiagnostics? of(Database db)=>_instances[db];
  void event(String name,{String? page,String? operation,String? operationId,int? count,int? status,int? milliseconds,int? bytes,int? pages,String? reason}) {
    if(_queue.length>=200) return;
    _queue.add({'time':DateTime.now().toUtc().toIso8601String(),'build':updateBuild,'event':name,
      if(page!=null)'page':page,if(operation!=null)'operation':operation,if(operationId!=null)'operationId':operationId,
      if(count!=null)'count':count,if(status!=null)'status':status,if(milliseconds!=null)'durationMs':milliseconds,
      if(bytes!=null)'bytes':bytes,if(pages!=null)'pages':pages,if(reason!=null)'reason':reason});
    _timer??=Timer(const Duration(seconds:1),(){_timer=null;unawaited(flush());});
  }
  Future<void> flush() async {
    if(_writing||_queue.isEmpty) return;
    _writing=true;
    final entries=List.of(_queue);_queue.clear();
    try {
      final dir=Directory('$directory/diagnostics');await dir.create(recursive:true);
      final file=File('${dir.path}/runtime.jsonl');
      if(await file.exists()) {
        final oversize=await file.length()>20*1024*1024;
        final expired=DateTime.now().difference(await file.lastModified())>const Duration(days:30);
        if(oversize || expired) {
          final old=File('${dir.path}/runtime.previous.jsonl');
          if(await old.exists()) await old.delete();
          await file.rename(old.path);
        }
      }
      await file.writeAsString('${entries.map(jsonEncode).join('\n')}\n',mode:FileMode.append);
    } catch (_) { /* Diagnostics must never interrupt business work. */ }
    finally {_writing=false;}
  }
  void close() {_timer?.cancel();_timer=null;unawaited(flush());}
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
