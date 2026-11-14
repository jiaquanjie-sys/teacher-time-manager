set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/mobile-$stamp
rollback=/opt/teacher-time-cloud/before-mobile-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-mobile-release.tar -C "$release"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs
test "$(sha256sum "$app/src/server.mjs" | cut -d ' ' -f 1)" = 463319565ad6be4b8f5cca7caa346319abf64ad2e2b68bede43bf6c49589fa99
for file in "$release"/src/*; do
  name=$(basename "$file")
  if [ "$name" != server.mjs ] && [ "$name" != mobile-push.mjs ]; then cmp "$file" "$app/src/$name"; fi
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
install -m 644 "$release/src/server.mjs" "$app/src/server.mjs"
install -m 644 "$release/src/mobile-push.mjs" "$app/src/mobile-push.mjs"
install -m 644 "$release/test/mobile-push.test.mjs" "$app/test/mobile-push.test.mjs"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do
  if curl -fsS http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
curl -fsS https://api.teacherdesk.top/health
test "$(curl -s -o /dev/null -w '%{http_code}' https://api.teacherdesk.top/v1/mobile/state)" = 401
DATA_DB=/var/lib/teacher-time-cloud/cloud.sqlite "$node" --input-type=module -e 'import {DatabaseSync} from "node:sqlite";const db=new DatabaseSync(process.env.DATA_DB,{readOnly:true});if(!db.prepare("SELECT 1 FROM sqlite_master WHERE type=? AND name=?").get("table","mobile_push_devices"))throw Error("mobile table missing");if(db.prepare("PRAGMA integrity_check").get().integrity_check!=="ok")throw Error("integrity");db.close();console.log("Mobile table installed; integrity ok");'
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
