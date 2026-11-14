set -eu
systemctl is-active teacher-time-cloud caddy
sha256sum /opt/teacher-time-cloud/current/src/server.mjs /opt/teacher-time-cloud/current/src/admin-web.mjs /opt/teacher-time-cloud/current/src/reviews.mjs /opt/teacher-time-cloud/current/src/membership.mjs
curl -fsS http://127.0.0.1:8080/health
