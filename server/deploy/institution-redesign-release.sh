set -eu
# 机构/薪资/同步协议 2026-12-06 服务端发布。须先本地 npm test 通过并上传 tar。
# 最低可同步版本保持关闭。机构删除与自动清理保持默认关闭。
EXPECTED_TAR_SHA256=e352009cf4ebb1de3c89f05d10a46bfa177703f91cae6acacc7e0a2876143a6f
node=/opt/node-v24.16.0-linux-x64/bin/node
app=/opt/teacher-time-cloud/current
tarball=/root/teacher-time-institution-redesign-release.tar
stamp=$(date -u +%Y%m%d-%H%M%S)
rollback=/opt/teacher-time-cloud/before-institution-redesign-$stamp.tar
dbbackup=/var/backups/teacher-time-cloud/before-institution-redesign-$stamp.sqlite

test "$(sha256sum "$tarball" | cut -d ' ' -f 1)" = "$EXPECTED_TAR_SHA256"

systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
latest=$(ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite | head -n 1)
install -m 600 -o teacher-time-cloud -g teacher-time-cloud "$latest" "$dbbackup"

parts=""
for p in src test tool package.json; do if [ -e "$app/$p" ]; then parts="$parts $p"; fi; done
tar -cf "$rollback" -C "$app" $parts
rollback_upgrade() {
  trap - EXIT
  systemctl stop teacher-time-cloud || true
  tar -xf "$rollback" -C "$app"
  systemctl start teacher-time-cloud
  printf '\n已恢复旧代码（%s）。数据库备份：%s\n' "$rollback" "$dbbackup"
}
trap rollback_upgrade EXIT

systemctl stop teacher-time-cloud
tar -xf "$tarball" -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5 6 7 8 9 10; do if curl -fsS http://127.0.0.1:8080/health; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health

code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
test "$(code -X POST http://127.0.0.1:8080/v1/login)" = 426
test "$(code -X POST http://127.0.0.1:8080/v2/sync/push)" = 401
test "$(code -X POST http://127.0.0.1:8080/v1/institution-codes)" = 401
test "$(code -X POST http://127.0.0.1:8080/v1/institution-deletions)" = 401
headers=$(curl -sI http://127.0.0.1:8080/health)
printf '%s' "$headers" | grep -qi 'x-ttm-server-now'
"$node" --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
for (const name of ['institution_code_reservations','institution_deletion_control','institution_deletion_jobs','institution_deletion_frozen']) {
  if (!db.prepare('SELECT 1 FROM sqlite_master WHERE type=? AND name=?').get('table', name)) throw Error('missing '+name);
}
const control=db.prepare('SELECT enabled, auto_clean_enabled FROM institution_deletion_control WHERE id=1').get();
if (!control || control.enabled!==0 || (control.auto_clean_enabled??0)!==0) throw Error('deletion switches must stay off');
if (db.prepare('PRAGMA quick_check').get().quick_check!=='ok') throw Error('integrity');
console.log(JSON.stringify({tablesOk:true,deletionDisabled:true,autoCleanDisabled:true}));
db.close();
JS

curl -fsS https://api.teacherdesk.top/health
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\n发布完成。代码回退包：%s；发布前数据库备份：%s\n' "$rollback" "$dbbackup"
