set -eu
app=/opt/teacher-time-cloud/current
systemctl is-active teacher-time-cloud caddy
sha256sum "$app/src/server.mjs"
test -f "$app/src/mobile-push.mjs" && sha256sum "$app/src/mobile-push.mjs" || true
curl -fsS https://api.teacherdesk.top/health
printf '\nMobile state authentication: '
curl -s -o /dev/null -w '%{http_code}\n' https://api.teacherdesk.top/v1/mobile/state
printf 'Node runtime: '
/opt/node-v24.16.0-linux-x64/bin/node --version
