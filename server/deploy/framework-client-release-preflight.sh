set -eu
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs status
