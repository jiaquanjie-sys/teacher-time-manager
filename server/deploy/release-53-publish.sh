set -eu
printf '%s\n' '747b75adcbda3ae517d712bb59d657710c0299484ac6f7d4d20c9cbab7c0b147  /root/TeacherTimeManager-0.2.40.ttmupdate' | sha256sum -c -
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.40 53
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
