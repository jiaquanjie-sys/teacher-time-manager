set -eu
umask 077
node=/opt/node-v24.16.0-linux-x64/bin/node
work=$(mktemp -d /var/tmp/ttm-framework-reconcile-XXXXXX)
trap 'rm -rf "$work"' EXIT
test "$(sha256sum /root/teacher-time-framework-release.tar | cut -d ' ' -f 1)" = d5d0435931d2ab7d347efb7c2b5db9b71809421766d1047dca8967e65abf723a
mkdir -p "$work/server" "$work/reports"
tar -xf /root/teacher-time-framework-release.tar -C "$work/server"
tar -xf /root/framework-official-precheck.tar -C "$work"
ln -s /opt/teacher-time-cloud/current/node_modules "$work/server/node_modules"
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
latest=$(ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite | head -n 1)
cp "$latest" "$work/cloud.sqlite"
chown -R teacher-time-cloud:teacher-time-cloud "$work"
result=0
runuser -u teacher-time-cloud -- "$node" "$work/server/tool/salary-precheck.mjs" --cloud "$work/cloud.sqlite" --out "$work/reports" --as-of 2026-11-07 || result=$?
install -d -m 700 /root/framework-precheck-20261107
cp "$work/reports/"* /root/framework-precheck-20261107/
cat "$work/reports/precheck-report.md"
exit "$result"
