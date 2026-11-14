set -eu
systemctl is-active teacher-time-cloud caddy
systemctl show teacher-time-cloud -p WorkingDirectory -p Environment
curl -fsS http://127.0.0.1:8080/health
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'import {DatabaseSync} from "node:sqlite";const db=new DatabaseSync("/var/lib/teacher-time-cloud/cloud.sqlite",{readOnly:true}); console.log("users",db.prepare("SELECT count(*) n FROM users").get().n);console.log("adminTable",!!db.prepare("SELECT 1 FROM sqlite_master WHERE name=?").get("administrators"));db.close();'
