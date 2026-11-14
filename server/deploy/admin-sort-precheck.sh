set -eu
systemctl is-active teacher-time-cloud.service caddy.service
sha256sum /opt/teacher-time-cloud/current/src/admin-web.mjs /opt/teacher-time-cloud/current/src/admin-app.js /opt/teacher-time-cloud/current/src/admin-style.css
