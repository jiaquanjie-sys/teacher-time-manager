set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/review-fix-$stamp
rollback=/opt/teacher-time-cloud/before-review-fix-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-review-fix-release.tar -C "$release"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs
# Refuse to overwrite unrelated server edits made outside this workspace.
for file in reviews.mjs membership.mjs admin.html admin-app.js admin-style.css; do
  cmp "$release/src/$file" "$app/src/$file"
done
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
tar -cf "$rollback" -C "$app" src test package.json
rollback_upgrade() {
  trap - EXIT
  tar -xf "$rollback" -C "$app"
  systemctl restart teacher-time-cloud
}
trap rollback_upgrade EXIT
systemctl stop teacher-time-cloud
tar -xf /root/teacher-time-review-fix-release.tar -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do
  if curl -fsS http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:8080/admin/ >/dev/null
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/admin/api/overview)" = 401
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
sha256sum "$app/src/server.mjs" "$app/src/admin-web.mjs"
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
