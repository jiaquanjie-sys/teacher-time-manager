set -eu
chown -R root:root /opt/node-v24.16.0-linux-x64
systemctl is-active teacher-time-cloud.service teacher-time-backup.timer
curl -fsS http://127.0.0.1:8080/health
echo
systemctl start teacher-time-backup.service
systemctl show teacher-time-backup.service -p Result
systemctl list-timers teacher-time-backup.timer --no-pager
ss -lntp | grep ':8080'
cd /opt/teacher-time-cloud/current
runuser -u teacher-time-cloud -- /opt/node-v24.16.0-linux-x64/bin/node --test test/*.test.mjs
latest=$(find /var/backups/teacher-time-cloud -maxdepth 1 -type f -name 'cloud-*.sqlite' | sort | tail -n 1)
test -n "$latest"
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'import {DatabaseSync} from "node:sqlite"; const db=new DatabaseSync(process.argv[1],{readOnly:true}); console.log("Backup check:",db.prepare("PRAGMA quick_check").get()); db.close();' "$latest"
stat -c '%U %a %n' /var/lib/teacher-time-cloud /var/backups/teacher-time-cloud
