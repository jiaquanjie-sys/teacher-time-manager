set -eu
printf '%s\n' 'b35333f77cd3cd99febe49620945816021481be61ae121b67f78d87f508b9eef  /root/TeacherTimeManager-0.2.41.ttmupdate' | sha256sum -c -
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.41 57
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
