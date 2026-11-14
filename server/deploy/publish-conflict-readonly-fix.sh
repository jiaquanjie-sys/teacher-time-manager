set -eu
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.38 39
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.build!==39||m.version!=="0.2.38")throw Error("Published release mismatch");console.log(m.version,m.build,r.forceInstall,r.minimumSyncVersion);'
