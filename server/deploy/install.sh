set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq ca-certificates curl xz-utils
VERSION=v24.16.0
ARCHIVE=node-${VERSION}-linux-x64.tar.xz
if [ ! -x /opt/node-${VERSION}-linux-x64/bin/node ]; then
  work=$(mktemp -d)
  cd "$work"
  curl -fL --connect-timeout 20 --max-time 120 -o "$ARCHIVE" "https://nodejs.org/dist/${VERSION}/${ARCHIVE}"
  curl -fL --connect-timeout 20 --max-time 60 -o SHASUMS256.txt "https://nodejs.org/dist/${VERSION}/SHASUMS256.txt"
  awk -v archive="$ARCHIVE" '$2==archive {print}' SHASUMS256.txt > checksum.txt
  test -s checksum.txt
  sha256sum -c checksum.txt
  tar -xJf "$ARCHIVE" -C /opt
fi
id teacher-time-cloud >/dev/null 2>&1 || useradd --system --home-dir /var/lib/teacher-time-cloud --shell /usr/sbin/nologin teacher-time-cloud
install -d -o root -g root -m 755 /opt/teacher-time-cloud/current
install -d -o teacher-time-cloud -g teacher-time-cloud -m 700 /var/lib/teacher-time-cloud /var/backups/teacher-time-cloud
tar -xf /root/teacher-time-release.tar -C /opt/teacher-time-cloud/current
chown -R root:root /opt/teacher-time-cloud/current
cat > /etc/systemd/system/teacher-time-cloud.service <<'EOF'
[Unit]
Description=Teacher Time Cloud API
After=network.target
[Service]
User=teacher-time-cloud
Group=teacher-time-cloud
WorkingDirectory=/opt/teacher-time-cloud/current
ExecStart=/opt/node-v24.16.0-linux-x64/bin/node src/server.mjs
Environment=HOST=127.0.0.1 PORT=8080 DATA_DIR=/var/lib/teacher-time-cloud REGISTRATION_OPEN=true
Restart=on-failure
RestartSec=5
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=/var/lib/teacher-time-cloud
MemoryMax=512M
[Install]
WantedBy=multi-user.target
EOF
cat > /usr/local/sbin/teacher-time-backup <<'EOF'
#!/bin/sh
set -eu
export DATA_DIR=/var/lib/teacher-time-cloud
umask 077
destination=/var/backups/teacher-time-cloud/cloud-$(date -u +%Y%m%d-%H%M%S).sqlite
/opt/node-v24.16.0-linux-x64/bin/node /opt/teacher-time-cloud/current/src/backup.mjs "$destination"
test ! -L /var/backups/teacher-time-cloud
find /var/backups/teacher-time-cloud -maxdepth 1 -type f -name 'cloud-*.sqlite' -mtime +14 -delete
EOF
chmod 755 /usr/local/sbin/teacher-time-backup
cat > /etc/systemd/system/teacher-time-backup.service <<'EOF'
[Unit]
Description=Teacher Time Cloud daily database backup
[Service]
Type=oneshot
User=teacher-time-cloud
ExecStart=/usr/local/sbin/teacher-time-backup
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=/var/lib/teacher-time-cloud /var/backups/teacher-time-cloud
EOF
cat > /etc/systemd/system/teacher-time-backup.timer <<'EOF'
[Unit]
Description=Teacher Time daily backup schedule
[Timer]
OnCalendar=*-*-* 03:10:00 Asia/Shanghai
Persistent=true
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now teacher-time-cloud.service teacher-time-backup.timer
sleep 2
curl -fsS http://127.0.0.1:8080/health
systemctl start teacher-time-backup.service
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --test test/*.test.mjs
systemctl is-active teacher-time-cloud.service teacher-time-backup.timer
ss -lntp | grep ':8080'
