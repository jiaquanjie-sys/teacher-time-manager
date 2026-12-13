set -eu
printf '%s\n' '245061d8b028190153a9b93c45c0558e8e0b505706fc20be2466664119496439  /root/TeacherTimeManager-0.2.46.ttmupdate' | sha256sum -c -
systemctl start teacher-time-backup.service
systemctl is-active teacher-time-cloud.service caddy.service teacher-time-backup.timer
/opt/node-v24.16.0-linux-x64/bin/node /root/framework-publish.mjs client 0.2.46 62
curl -fsS https://api.teacherdesk.top/v1/updates/latest | /opt/node-v24.16.0-linux-x64/bin/node --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.46"||m.build!==62||r.forceInstall!==false||r.minimumSyncVersion!==null)throw Error("Public release mismatch");console.log(m.version,m.build,"forceInstall="+r.forceInstall,"minimumSyncVersion="+r.minimumSyncVersion);'
