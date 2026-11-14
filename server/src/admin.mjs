import { DatabaseSync } from 'node:sqlite';
import { resolve } from 'node:path';
import { writeFileSync } from 'node:fs';
import { installMembership, issueCodes, setSuspended, revokeCode } from './membership.mjs';

// Local administration remains available to the server OS account.
// The web administrator uses separate authentication in admin-web.mjs.
const [command, ...args] = process.argv.slice(2);
const db = new DatabaseSync(resolve(process.env.DATA_DIR ?? './data', 'cloud.sqlite'));
db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;');
try {
  installMembership(db);
  switch (command) {
    case 'issue': {
      const [days, count, output, ...note] = args;
      if (!output) throw new Error('issue <30|180|365> <数量> <输出文件.json> [备注]');
      // Reserve the output first: never consume codes when the destination
      // exists, or accidentally overwrite an earlier unsent batch.
      writeFileSync(output, '', { flag:'wx', mode:0o600 });
      const codes = issueCodes(db, { days:Number(days),count:Number(count),note:note.join(' ') });
      writeFileSync(output, JSON.stringify(codes,null,2), { mode:0o600, flush:true });
      console.log(`已生成${codes.length}个授权码，保存在 ${output}。原码无法从数据库找回，请妥善保存。`);
      break;
    }
    case 'users':
      console.table(db.prepare('SELECT u.email,m.expires,m.suspended FROM users u LEFT JOIN memberships m ON m.user_id=u.id').all().map(r=>({...r, expires:r.expires?new Date(r.expires).toISOString():'未开通'})));
      break;
    case 'codes':
      console.table(db.prepare('SELECT c.id,c.days,c.note,c.revoked,u.email AS redeemed_by,c.redeemed_at FROM activation_codes c LEFT JOIN users u ON u.id=c.redeemed_by ORDER BY c.created DESC').all());
      break;
    case 'history':
      console.table(db.prepare('SELECT e.kind,e.code_id,e.created,e.old_expires,e.new_expires,e.note FROM membership_events e JOIN users u ON e.user_id=u.id WHERE u.email=? ORDER BY e.created').all((args[0]??'').toLowerCase()));
      break;
    case 'revoke-code': {
      revokeCode(db,args[0]??'');
      console.log('未使用授权码已停用'); break;
    }
    case 'suspend': case 'resume':
      setSuspended(db,args[0]??'',command==='suspend',args.slice(1).join(' '));
      console.log(command==='suspend'?'账号会员已停用':'账号会员已恢复（仍按原到期时间）'); break;
    default: throw new Error('命令：issue / users / codes / history <邮箱> / revoke-code <码ID> / suspend <邮箱> [原因] / resume <邮箱> [原因]');
  }
} catch (e) { console.error(e.message); process.exitCode=1; }
finally { db.close(); }
