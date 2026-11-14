set -eu
# 计薪规则框架版本（服务端结构 52、客户端 0.2.37）上线前检查：只在正式数据的**副本**上运行，不停服务、不改正式库。
# 前置：本机 server/ 下 npm test 全部通过；node deploy/make-framework-release.mjs --out deploy/teacher-time-framework-release.tar
#       生成发布包；把发布包上传到 /root/teacher-time-framework-release.tar，并把输出的 SHA-256 填到下面。
# 副本含全部用户资料：放在仅运行账号可读的临时目录，结束（含失败）时删除。
EXPECTED_TAR_SHA256=e235b34c37f32591ba1bd508d66d8c3f8b3e54da3e07743aa2ef6d5da294adac
node=/opt/node-v24.16.0-linux-x64/bin/node
app=/opt/teacher-time-cloud/current
tarball=/root/teacher-time-framework-release.tar
keyfile=/etc/teacher-time-cloud/rule-signing-key.pem
stamp=$(date -u +%Y%m%d-%H%M%S)
work=/var/tmp/ttm-framework-predeploy-$stamp

test "$(sha256sum "$tarball" | cut -d ' ' -f 1)" = "$EXPECTED_TAR_SHA256"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT
install -d -m 700 -o teacher-time-cloud -g teacher-time-cloud "$work" "$work/data" "$work/release"

# 1. 用现有备份工具（SQLite 备份接口，含 WAL）得到一致的正式库副本
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
latest=$(ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite | head -n 1)
install -m 600 -o teacher-time-cloud -g teacher-time-cloud "$latest" "$work/data/cloud.sqlite"
install -m 600 -o teacher-time-cloud -g teacher-time-cloud /dev/null "$work/data/PREDEPLOY_COPY"

# 2. 解开新版（与正式目录分开）
tar -xf "$tarball" -C "$work/release"
ln -s "$app/node_modules" "$work/release/node_modules"
chown -R teacher-time-cloud:teacher-time-cloud "$work/release"
cd "$work/release"

# 3. 在副本上跑新版全部安装步骤：新表、加列、期间记录唯一索引（任务 13 风险）、官方机构种子、评价目录关联、条数不变
signing=""
if [ -f "$keyfile" ]; then signing="$keyfile"; fi
runuser -u teacher-time-cloud -- env TTM_RULE_SIGNING_KEY_FILE="$signing" "$node" tool/framework-predeploy-check.mjs --data "$work/data"

# 4. 服务端测试。仓库外没有 packages/、rule-packs/、docs/ 的测试会按说明跳过；以下 3 项读取仓库文件、在服务器上必然失败，
#    排除在外（它们已在本机仓库内的 npm test 中通过）：rule-framework-schema.test.mjs 整个文件、
#    「precheck: classification…」「headers negotiate a schema…」。
tests=$(ls test/*.test.mjs | grep -v 'test/rule-framework-schema.test.mjs')
runuser -u teacher-time-cloud -- timeout 900 "$node" --test --test-timeout=120000 \
  --test-skip-pattern='^(precheck: classification on a synthetic account|headers negotiate a schema no higher than the app version whitelist)' $tests

printf '\n上线前检查通过：%s 的副本已删除\n' "$latest"
