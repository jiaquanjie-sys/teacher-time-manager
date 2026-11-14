set -eu
key=/etc/teacher-time-cloud/rule-signing-key.pem
test ! -e "$key"
test -f /root/ttm-rule-signing-key.pem
install -d -m 750 -o root -g teacher-time-cloud /etc/teacher-time-cloud
install -m 640 -o root -g teacher-time-cloud /root/ttm-rule-signing-key.pem "$key"
runuser -u teacher-time-cloud -- /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e '
import {readFileSync} from "node:fs";
import {createPrivateKey,createPublicKey,createHash} from "node:crypto";
const raw=createPublicKey(createPrivateKey(readFileSync(process.argv[1]))).export({type:"spki",format:"der"}).subarray(-32);
const id="ed25519:"+createHash("sha256").update(raw).digest("hex").slice(0,16);
if(id!=="ed25519:4707a931a2d44aa9")throw Error("Signing key mismatch");
console.log(id);' "$key"
rm -f /root/ttm-rule-signing-key.pem
stat -c '%U:%G %a' "$key"
