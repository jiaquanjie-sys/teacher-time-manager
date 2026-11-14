set -eu
install -d -m 700 /root/framework-rule-packs
tar -xf /root/framework-official-precheck.tar -C /root/framework-rule-packs
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs rules
