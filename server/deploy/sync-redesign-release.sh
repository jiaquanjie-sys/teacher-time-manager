set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/sync-redesign-$stamp
rollback=/opt/teacher-time-cloud/before-sync-redesign-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-sync-release.tar -C "$release"
ln -s "$app/node_modules" "$release/node_modules"
ln -s "$app/tool" "$release/tool"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs

test "$(sha256sum "$app/src/server.mjs" | cut -d ' ' -f 1)" = 47d9ece0d40779f37006bf45558c1532a019a3c7444ca78bb2768c88bb50051e
test "$(sha256sum "$app/src/data-transfers.mjs" | cut -d ' ' -f 1)" = f0854f86f0f27736214013a1480b4d1307dd688eb59d87862a34ccbf925e6a2f
test ! -e "$app/src/record-sync.mjs"
test ! -e "$app/src/offline-lease.mjs"

for file in account-profiles.mjs admin-app.js admin-create.mjs admin-style.css admin-updates.js admin-web.mjs admin.html admin.mjs backup.mjs data-integrity.mjs data-pack-relations.json data-pack-schema.sql data-pack-tables.json delete-account.mjs membership.mjs mobile-push.mjs reviews.mjs update-package.mjs update-public-key.pem updates.mjs wallpapers.mjs; do
  cmp "$release/src/$file" "$app/src/$file"
done

systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success

tar -cf "$rollback" -C "$app" src test package.json
rollback_upgrade() { trap - EXIT; tar -xf "$rollback" -C "$app"; systemctl restart teacher-time-cloud; }
trap rollback_upgrade EXIT

systemctl stop teacher-time-cloud
tar -xf /root/teacher-time-sync-release.tar -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health

test "$(curl -s -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:8080/v2/offline-lease)" = 401
test "$(curl -s -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:8080/v2/sync/pull)" = 401
test "$(curl -s -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:8080/v2/sync/push)" = 401

curl -fsS https://api.teacherdesk.top/health
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
