set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
printf '%s\n' 'd2474b9dacd931d176fd3055cdae95536787b0df1180a8f7f4322b88c2603bb3  /opt/teacher-time-cloud/current/src/support-diagnostics.mjs' '6eb5cd008c8c192129800c828aa4ebbcb72009d0684a84ebb29261c3bf3a371b  /root/support-diagnostics-final.mjs' | sha256sum -c -
backup="$app/src/support-diagnostics.mjs.before-final-guard"
cp "$app/src/support-diagnostics.mjs" "$backup"
rollback(){ trap - EXIT; cp "$backup" "$app/src/support-diagnostics.mjs"; systemctl restart teacher-time-cloud; }
trap rollback EXIT
install -m 644 /root/support-diagnostics-final.mjs "$app/src/support-diagnostics.mjs"
"$node" --check "$app/src/support-diagnostics.mjs"
systemctl restart teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health >/dev/null; then break; fi; sleep 1; done
curl -fsS https://api.teacherdesk.top/health
test "$(curl -s -o /dev/null -w '%{http_code}' https://api.teacherdesk.top/v1/support/capabilities)" = 401
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
