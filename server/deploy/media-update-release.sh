set -eu
app=/opt/teacher-time-cloud/current
export PATH=/opt/node-v24.16.0-linux-x64/bin:$PATH
stamp=$(date -u +%Y%m%d-%H%M%S)
release=/opt/teacher-time-cloud/media-update-$stamp
rollback=/opt/teacher-time-cloud/before-media-update-$stamp.tar
install -d -m 755 "$release"
tar -xf /root/teacher-time-media-update.tar -C "$release"
cd "$app"
node --input-type=module <<'JS'
import {readFileSync,readdirSync} from 'node:fs';
import {createHash} from 'node:crypto';
const expected=JSON.parse(readFileSync('/root/media-update-baseline.json','utf8').replace(/^\uFEFF/,''));
for(const name of readdirSync('src')) {
 if(createHash('sha256').update(readFileSync('src/'+name)).digest('hex')!==expected[name])throw Error('Server source changed: '+name);
}
console.log('Server baseline verified');
JS
cd "$release"
npm ci --omit=dev --ignore-scripts --no-audit --no-fund
runuser -u teacher-time-cloud -- node --test test/*.test.mjs
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
tar -cf "$rollback" -C "$app" src test package.json
rollback_upgrade() { trap - EXIT; tar -xf "$rollback" -C "$app"; systemctl restart teacher-time-cloud; }
trap rollback_upgrade EXIT
systemctl stop teacher-time-cloud
cp -a "$release/src/." "$app/src/"
cp -a "$release/test/." "$app/test/"
cp "$release/package.json" "$release/package-lock.json" "$app/"
cp -a "$release/node_modules" "$app/"
install -d "$app/tool"
cp "$release/tool/update-release.mjs" "$app/tool/"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health >/dev/null
curl -fsS http://127.0.0.1:8080/admin/updates.js | grep -q 'update-package'
curl -fsS http://127.0.0.1:8080/admin/update-package.mjs | grep -q 'TTMUPD1'
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/admin/api/wallpaper-image?id=test)" = 401
cd "$app"
# Precompute existing wallpapers sequentially so their first preview is fast.
runuser -u teacher-time-cloud -- node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
import {installWallpapers,wallpaperThumbnail} from './src/wallpapers.mjs';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite');
db.exec('PRAGMA busy_timeout=5000');installWallpapers(db);
let originals=0,thumbs=0,failed=0;
for(const row of db.prepare('SELECT id,length(data) bytes FROM managed_wallpapers').all()) {
 try {const image=await wallpaperThumbnail(db,row.id);originals+=row.bytes;thumbs+=Buffer.from(image.data,'base64').length;}
 catch {failed++;}
}
db.close();console.log(JSON.stringify({originalBytes:originals,thumbnailBytes:thumbs,failed}));
JS
curl -fsS https://api.teacherdesk.top/health >/dev/null
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
