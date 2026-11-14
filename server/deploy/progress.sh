ps -eo pid,etime,args | grep -E 'curl|apt-get|node-v24|teacher-time-cloud' | grep -v grep || true
ls -ld /opt/node-v24.16.0-linux-x64 /opt/teacher-time-cloud/current 2>/dev/null || true
