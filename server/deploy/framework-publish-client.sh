set -eu
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.build!==38||!r.forceInstall||r.minimumSyncVersion!==null)throw Error("Public release mismatch");console.log(m.version,m.build,r.forceInstall,r.minimumSyncVersion);'
