import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';

class InstitutionStaffReviewRepository {
  InstitutionStaffReviewRepository(this.db);
  final Database db;

  List<Row> list(String institutionId) => db.select(
      'SELECT * FROM institution_staff_reviews WHERE institution_id=? ORDER BY updated_at DESC,id',
      [institutionId]);

  void save(
      {String? id,
      required String institutionId,
      required String name,
      required String role,
      required int rating,
      required String comment}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw const AppException('请填写1至80字人员姓名');
    }
    if (!['consultant', 'head_teacher'].contains(role) ||
        rating < 1 ||
        rating > 5) {
      throw const AppException('请选择人员角色及1至5星评分');
    }
    if (comment.length > 2000) throw const AppException('点评最多2000字');
    inTransaction(db, () {
      if (db.select('SELECT 1 FROM salary_institutions WHERE id=?',
          [institutionId]).isEmpty) {
        throw const AppException('机构不存在，请刷新后重试');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      if (id == null) {
        db.execute(
            'INSERT INTO institution_staff_reviews VALUES(?,?,?,?,?,?,?,?)', [
          newUuid(),
          institutionId,
          trimmed,
          role,
          rating,
          comment.trim(),
          now,
          now
        ]);
      } else {
        if (db.select(
            'SELECT 1 FROM institution_staff_reviews WHERE id=? AND institution_id=?',
            [id, institutionId]).isEmpty) {
          throw const AppException('评价不存在，请刷新后重试');
        }
        db.execute(
            'UPDATE institution_staff_reviews SET staff_name=?,role=?,rating=?,comment=?,updated_at=? WHERE id=? AND institution_id=?',
            [trimmed, role, rating, comment.trim(), now, id, institutionId]);
      }
    });
  }

  void delete(String id, String institutionId) => inTransaction(db, () {
        db.execute(
            'DELETE FROM institution_staff_reviews WHERE id=? AND institution_id=?',
            [id, institutionId]);
      });
}
