set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
cd "$app"
printf '%s\n' 'bcda774344549c26252b7a53d1ace12006c9dce2ce30bbad5bf617dc877d19e3  src/admin-web.mjs' '7cb76dbf9c489ec6ad0afd3cdedd86ddd5a410d78e6668442f0881b491dbde28  src/admin-app.js' 'b356565bde16b4a77f269c27df454100b13d16f709793063dd2221bf7dec2e02  src/admin-style.css' | sha256sum -c -
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
stamp=$(date -u +%Y%m%d-%H%M%S)
rollback=/opt/teacher-time-cloud/admin-sort-before-$stamp.tar
tar -cf "$rollback" src/admin-web.mjs src/admin-app.js src/admin-style.css
rollback_on_error(){ trap - EXIT; tar -xf "$rollback" -C "$app"; systemctl restart teacher-time-cloud; }
trap rollback_on_error EXIT
tar -xf /root/admin-sort-update.tar -C "$app"
"$node" --check src/admin-web.mjs
"$node" --check src/admin-app.js
systemctl restart teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health >/dev/null; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
"$node" /root/verify-admin-sort.mjs
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
