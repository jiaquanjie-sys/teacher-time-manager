set -eu
cd /opt/teacher-time-cloud/current
sha256sum src/server.mjs src/admin-web.mjs src/admin-app.js src/admin.html src/mobile-push.mjs src/reviews.mjs src/data-transfers.mjs
systemctl is-active teacher-time-cloud
