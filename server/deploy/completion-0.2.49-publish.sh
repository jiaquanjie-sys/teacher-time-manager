set -eu
printf '%s\n' 'd6774a9ef12d1a9c35feec0f561daa5767f7268ea8421f2853cad69fd3578b8c  /root/TeacherTimeManager-0.2.49.ttmupdate' | sha256sum -c -
systemctl start teacher-time-backup.service
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.49 65
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.49"||m.build!==65||r.forceInstall!==false||r.minimumSyncVersion!==null)throw Error("Public release mismatch");console.log(m.version,m.build,"forceInstall="+r.forceInstall,"minimumSyncVersion="+r.minimumSyncVersion);'
