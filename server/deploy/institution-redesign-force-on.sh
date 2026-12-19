set -eu
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs policy 0.2.47 63 --force-install
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.47"||m.build!==63||r.forceInstall!==true||r.minimumSyncVersion!==null)throw Error("force policy mismatch");console.log(m.version,m.build,"forceInstall="+r.forceInstall);'
