set -eu
cd /opt/teacher-time-cloud/current
sha256sum src/*
cat package.json
systemctl is-active teacher-time-cloud
