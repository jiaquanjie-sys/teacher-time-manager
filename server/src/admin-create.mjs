import { DatabaseSync } from 'node:sqlite';
import { resolve } from 'node:path';
import { createAdministrator } from './admin-web.mjs';
const password = process.env.ADMIN_PASSWORD;
delete process.env.ADMIN_PASSWORD;
const db = new DatabaseSync(resolve(process.env.DATA_DIR ?? './data','cloud.sqlite'));
db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000');
try {
  await createAdministrator(db,process.argv[2] ?? '',password);
  console.log('管理员已创建。请访问 /admin/ 登录。');
} catch(e) { console.error(e.status ? e.message : '创建失败，请检查数据库路径及管理员名是否已存在'); process.exitCode=1; }
finally { db.close(); }
