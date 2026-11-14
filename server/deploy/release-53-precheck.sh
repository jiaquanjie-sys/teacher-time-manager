set -eu
systemctl start teacher-time-backup.service
systemctl show teacher-time-backup.service -p Result -p ExecMainStatus
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
curl -fsS http://127.0.0.1:8080/health
printf '\n'
/opt/node-v24.16.0-linux-x64/bin/node -e "fetch('http://127.0.0.1:8080/v1/updates/latest').then(r=>r.json()).then(d=>{const m=JSON.parse(Buffer.from(d.release.payload,'base64'));console.log(JSON.stringify({version:m.version,build:m.build,forceInstall:d.forceInstall,minimumSyncVersion:d.minimumSyncVersion}))})"
