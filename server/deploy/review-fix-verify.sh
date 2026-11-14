set -eu
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
curl -fsS https://api.teacherdesk.top/health
test "$(curl -s -o /dev/null -w '%{http_code}' https://api.teacherdesk.top/admin/api/overview)" = 401
sha256sum /opt/teacher-time-cloud/current/src/server.mjs /opt/teacher-time-cloud/current/src/admin-web.mjs
