set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/wallpapers-$stamp
rollback=/opt/teacher-time-cloud/before-wallpapers-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-wallpapers-release.tar -C "$release"
cd "$release"
runuser -u teacher-time-cloud -- "$node" --test test/*.test.mjs
test "$(sha256sum "$app/src/server.mjs" | cut -d ' ' -f 1)" = 1e1212eb75be6a03417cd2860d6662d1dd06a3f5c82acd5bce3de9072c511c96
test "$(sha256sum "$app/src/admin-web.mjs" | cut -d ' ' -f 1)" = c0cdd021a7507533fdea01cdcf54f4cf74b28e6dc0824cb43e08227ec666407d
for file in reviews.mjs membership.mjs admin-style.css; do cmp "$release/src/$file" "$app/src/$file"; done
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
tar -xf /root/teacher-time-wallpapers-release.tar -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do
  if curl -fsS http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:8080/admin/ | grep -q 'data-requests'
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/admin/api/download-all)" = 401
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/v1/data-requests)" = 401
DATA_DB=/var/lib/teacher-time-cloud/cloud.sqlite "$node" --input-type=module -e 'import {DatabaseSync} from "node:sqlite"; const db=new DatabaseSync(process.env.DATA_DB,{readOnly:true}); for(const name of ["data_requests","legacy_migrations","account_profiles","managed_wallpapers"]) {if(!db.prepare("SELECT 1 FROM sqlite_master WHERE type=? AND name=?").get("table",name))throw Error(name);} if(db.prepare("PRAGMA integrity_check").get().integrity_check!=="ok")throw Error("integrity"); console.log("Transfer tables installed; database integrity ok");db.close();'
curl -fsS https://api.teacherdesk.top/health
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
sha256sum "$app/src/server.mjs" "$app/src/admin-web.mjs"
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"

