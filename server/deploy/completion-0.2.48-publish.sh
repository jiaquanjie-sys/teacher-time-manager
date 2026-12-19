set -eu
printf '%s\n' '6e021a318e182032a831e58a7dc124538abe788036cea65167b949244b178b0d  /root/TeacherTimeManager-0.2.48.ttmupdate' | sha256sum -c -
systemctl start teacher-time-backup.service
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.48 64
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.48"||m.build!==64||r.forceInstall!==false||r.minimumSyncVersion!==null)throw Error("Public release mismatch");console.log(m.version,m.build,"forceInstall="+r.forceInstall,"minimumSyncVersion="+r.minimumSyncVersion);'
