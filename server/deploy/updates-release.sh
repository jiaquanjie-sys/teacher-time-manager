set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/updates-$stamp
rollback=/opt/teacher-time-cloud/before-updates-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-updates-release.tar -C "$release"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs
test "$(sha256sum "$app/src/server.mjs" | cut -d ' ' -f 1)" = 1eab7ea9d0e8ea1fe4e46618728e2adc686c233e277c132ae97e62b45de8e899
test "$(sha256sum "$app/src/admin-web.mjs" | cut -d ' ' -f 1)" = 78314a24f566480adb30d9fb8e996c9df549364e31ccfce58d57f5d523ce21af
test "$(sha256sum "$app/src/admin-app.js" | cut -d ' ' -f 1)" = 936840f6e52fed923925f830a3e32fbe2aa8b206ae598d153d3407d4d5eeeb43
test "$(sha256sum "$app/src/admin.html" | cut -d ' ' -f 1)" = 6022c68b5b99c002b089fb6e8bf16ebebeb11c4368c716909413bfcdf1a9969c
for file in "$app"/src/*; do
  case "$(basename "$file")" in server.mjs|admin-web.mjs|admin-app.js|admin.html) continue;; esac
  cmp "$file" "$release/src/$(basename "$file")"
done
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
tar -cf "$rollback" -C "$app" src test package.json
rollback_upgrade() { trap - EXIT; tar -xf "$rollback" -C "$app"; systemctl restart teacher-time-cloud; }
trap rollback_upgrade EXIT
systemctl stop teacher-time-cloud
tar -xf /root/teacher-time-updates-release.tar -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/v1/updates/latest | grep -q '"release":null'
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/admin/api/updates)" = 401
curl -fsS http://127.0.0.1:8080/admin/ | grep -q 'updates.js'
curl -fsS https://api.teacherdesk.top/v1/updates/latest
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
