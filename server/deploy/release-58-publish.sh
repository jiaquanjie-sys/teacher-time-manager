set -eu
printf '%s\n' 'b791e98a48b8b696cc479dd4a8282f5e972137deb5a61d332243ec6083c1a457  /root/TeacherTimeManager-0.2.42.ttmupdate' | sha256sum -c -
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.42 58
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
