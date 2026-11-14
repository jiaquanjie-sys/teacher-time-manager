set -eu
echo "=== host ==="; uname -a; uptime
echo "=== service ==="; systemctl is-active teacher-time-cloud; systemctl is-active teacher-time-backup.timer
echo "=== node ==="; /opt/node-v24.16.0-linux-x64/bin/node --version
echo "=== app dir ==="; ls /opt/teacher-time-cloud/current 2>/dev/null | head -30
echo "=== data dir ==="; ls -la /var/lib/teacher-time-cloud 2>/dev/null | head -20
echo "=== db size ==="; du -h /var/lib/teacher-time-cloud/cloud.sqlite 2>/dev/null || echo "no cloud.sqlite"
echo "=== backups ==="; ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite 2>/dev/null | head -5
echo "=== keyfile ==="; ls -la /etc/teacher-time-cloud/rule-signing-key.pem 2>/dev/null || echo "no keyfile"
echo "=== tarball sha ==="; sha256sum /root/teacher-time-framework-release.tar 2>/dev/null
echo "=== dropin ==="; cat /etc/systemd/system/teacher-time-cloud.service.d/rule-framework.conf 2>/dev/null || echo "no dropin"
echo "=== unit env ==="; systemctl show teacher-time-cloud -p Environment 2>/dev/null
