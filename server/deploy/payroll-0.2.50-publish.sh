set -eu
printf '%s\n' '1aead00d67d65da1f305f600c1879746bdc8dee8474012444967149354b45dc8  /root/TeacherTimeManager-0.2.50.ttmupdate' | sha256sum -c -
systemctl start teacher-time-backup.service
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.50 66 --force-install
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.50"||m.build!==66||r.forceInstall!==true||r.minimumSyncVersion!==null)throw Error("Public release mismatch");console.log(m.version,m.build,"forceInstall="+r.forceInstall,"minimumSyncVersion="+r.minimumSyncVersion);'
