import { DatabaseSync, backup } from 'node:sqlite';
import { resolve } from 'node:path';
const destination = process.argv[2];
if (!destination) throw new Error('Usage: node src/backup.mjs /backups/cloud-YYYYMMDD.sqlite');
const db = new DatabaseSync(resolve(process.env.DATA_DIR ?? './data', 'cloud.sqlite'), { readOnly:true });
try { await backup(db,destination); console.log('Backup completed'); }
finally { db.close(); }
