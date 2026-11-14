set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/admin-release-$stamp
rollback=/opt/teacher-time-cloud/before-admin-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-admin-release.tar -C "$release"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs
systemctl start teacher-time-backup.service
systemctl show teacher-time-backup.service -p Result
tar -cf "$rollback" -C "$app" src test package.json
rollback_upgrade() {
  trap - EXIT
  tar -xf "$rollback" -C "$app"
  systemctl restart teacher-time-cloud
}
trap rollback_upgrade EXIT
systemctl stop teacher-time-cloud
tar -xf /root/teacher-time-admin-release.tar -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do
  if curl -fsS http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:8080/admin/ >/dev/null
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/admin/api/overview)" = 401
cd "$app"
DATA_DIR=/var/lib/teacher-time-cloud "$node" --input-type=module <<'JS'
import { DatabaseSync } from 'node:sqlite';
import { randomBytes } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { createAdministrator } from './src/admin-web.mjs';
const db = new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite');
db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000');
if (!db.prepare('SELECT 1 FROM administrators LIMIT 1').get()) {
  const password = randomBytes(24).toString('base64url');
  await createAdministrator(db,'owner',password);
  writeFileSync('/root/teacher-time-admin-initial.json',JSON.stringify({url:'https://api.teacherdesk.top/admin/',username:'owner',password},null,2),{mode:0o600,flag:'wx'});
  console.log('Initial administrator created; credentials saved privately.');
} else console.log('Existing administrators preserved.');
console.log('Database integrity:',db.prepare('PRAGMA quick_check').get());
db.close();
JS
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
