import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

/// Account-local drafts stay writable even when the business DB is read-only.
/// They are never uploaded as business records or written into diagnostics.
class EditorDrafts {
  EditorDrafts._(this.file) {
    try {if(file?.existsSync()==true) _values=Map<String,dynamic>.from(jsonDecode(file!.readAsStringSync()) as Map);} catch (_) {}
  }
  final File? file;
  Map<String,dynamic> _values={};
  static final _instances=Expando<EditorDrafts>();
  static EditorDrafts of(Database db)=>_instances[db]??=EditorDrafts._(_file(db));
  static File? _file(Database db) {
    final path=db.select('PRAGMA database_list').first['file'] as String;
    return path.isEmpty?null:File('${File(path).parent.path}/editing-drafts.json');
  }
  Map<String,dynamic>? read(String key) => _values[key] is Map?Map<String,dynamic>.from(_values[key] as Map):null;
  void save(String key,Map<String,dynamic> value) {
    _values[key]=value;
    _write();
  }
  void remove(String key) {_values.remove(key);_write();}
  void _write() {
    if(file==null) return;
    final encoded=jsonEncode(_values);
    if(encoded.length>2*1024*1024) throw StateError('草稿空间不足，请先保存或清理旧草稿');
    final temp=File('${file!.path}.tmp');
    temp.writeAsStringSync(encoded,flush:true);
    temp.renameSync(file!.path);
  }
}
