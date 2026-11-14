set -eu
# 计薪规则框架版本（服务端结构 52）正式发布。须先运行 framework-predeploy-check.sh 并通过。
# 发布后「最低可同步版本」保持关闭（MIN_SYNC_APP_VERSION 为空、后台发布记录未设置）：0.2.34 与已安装安卓版照常同步。
# 签名密钥：离线生成后放 /etc/teacher-time-cloud/rule-signing-key.pem（root:teacher-time-cloud 0640）；不存在时照常发布，
# 只是后台不能发布官方规则包（见 server/README-admin.md「规则签名密钥」）。
EXPECTED_TAR_SHA256=e235b34c37f32591ba1bd508d66d8c3f8b3e54da3e07743aa2ef6d5da294adac
node=/opt/node-v24.16.0-linux-x64/bin/node
app=/opt/teacher-time-cloud/current
tarball=/root/teacher-time-framework-release.tar
keyfile=/etc/teacher-time-cloud/rule-signing-key.pem
dropin=/etc/systemd/system/teacher-time-cloud.service.d/rule-framework.conf
stamp=$(date -u +%Y%m%d-%H%M%S)
rollback=/opt/teacher-time-cloud/before-framework-$stamp.tar
dbbackup=/var/backups/teacher-time-cloud/before-framework-$stamp.sqlite

test "$(sha256sum "$tarball" | cut -d ' ' -f 1)" = "$EXPECTED_TAR_SHA256"

# 1. 发布前整库备份；另存一份不会被 14 天清理的副本（文件名不以 cloud- 开头）
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
latest=$(ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite | head -n 1)
install -m 600 -o teacher-time-cloud -g teacher-time-cloud "$latest" "$dbbackup"

# 2. 代码回退包与原 systemd 配置
parts=""
for p in src test tool package.json; do if [ -e "$app/$p" ]; then parts="$parts $p"; fi; done
tar -cf "$rollback" -C "$app" $parts
had_dropin=0
if [ -f "$dropin" ]; then cp "$dropin" "$dropin.before-$stamp"; had_dropin=1; fi
rollback_upgrade() {
  trap - EXIT
  systemctl stop teacher-time-cloud || true
  rm -rf "$app/src/vendor"
  tar -xf "$rollback" -C "$app"
  if [ "$had_dropin" = 1 ]; then cp "$dropin.before-$stamp" "$dropin"; else rm -f "$dropin"; fi
  systemctl daemon-reload
  systemctl start teacher-time-cloud
  printf '\n已恢复旧代码（%s）。新版安装时新增的表和列仍在数据库中；如需连同数据库一起回退：停服务后用 %s 恢复 cloud.sqlite（先删除旧 WAL/SHM），会丢失发布后的写入。\n' "$rollback" "$dbbackup"
}
trap rollback_upgrade EXIT

# 3. 环境变量（追加到原 unit 的 Environment）：签名密钥文件；最低可同步版本保持关闭
signing=""
if [ -f "$keyfile" ]; then
  test "$(stat -c '%U:%G %a' "$keyfile")" = "root:teacher-time-cloud 640"
  signing="$keyfile"
fi
install -d -m 755 "$(dirname "$dropin")"
cat > "$dropin" <<EOF
[Service]
Environment=TTM_RULE_SIGNING_KEY_FILE=$signing
Environment=MIN_SYNC_APP_VERSION=
EOF
systemctl daemon-reload

# 4. 替换代码（整个 src/、test/、tool/ 与 package.json；依赖仍为 sharp 0.35.5，沿用现有 node_modules）
systemctl stop teacher-time-cloud
tar -xf "$tarball" -C "$app"
chown -R root:root "$app"
systemctl start teacher-time-cloud
for attempt in 1 2 3 4 5 6 7 8 9 10; do if curl -fsS http://127.0.0.1:8080/health; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health

# 5. 冒烟：新接口都在登录之后；后台脚本可访问；引擎与清单一致；同步结构 52
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
test "$(code http://127.0.0.1:8080/v1/rule-catalog)" = 401
test "$(code http://127.0.0.1:8080/v2/rule-migration/status)" = 401
test "$(code http://127.0.0.1:8080/v2/salary/status)" = 401
test "$(code -X POST http://127.0.0.1:8080/v2/sync/bootstrap)" = 401
test "$(code -X POST http://127.0.0.1:8080/v2/sync/push)" = 401
for asset in rules.js rule-shares.js rule-submissions.js; do test "$(code http://127.0.0.1:8080/admin/$asset)" = 200; done
cd "$app"
runuser -u teacher-time-cloud -- "$node" --input-type=module -e "
const m = await import('./src/salary-engine.mjs');
const i = m.engineInfo(), f = m.engineManifest();
if (i.engineId !== f.engineId || i.artifactSha256 !== f.artifact.sha256) throw Error('引擎产物与清单不一致');
const s = JSON.parse((await import('node:fs')).readFileSync('./src/data-pack-tables.json', 'utf8')).schemaVersion;
if (s !== 52) throw Error('同步结构不是 52：' + s);
console.log('引擎 ' + i.engineId + '，同步结构 ' + s);"
if journalctl -u teacher-time-cloud --since "-2 min" --no-pager | grep -E 'Error|UNIQUE constraint'; then exit 1; fi

curl -fsS https://api.teacherdesk.top/health
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\n发布完成。代码回退包：%s；发布前数据库备份：%s\n' "$rollback" "$dbbackup"
