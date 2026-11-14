set -eu
printf '%s  %s\n' '29431087e227845a4a498005c24d882abd5babaec53b2963a0ebdabc32947e89' '/root/TeacherTimeManager-0.2.39.ttmupdate' | sha256sum -c -
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.39 44
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
