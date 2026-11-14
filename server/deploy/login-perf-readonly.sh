set -eu
/opt/node-v24.16.0-linux-x64/bin/node /root/login-perf-readonly.mjs
systemctl is-active teacher-time-cloud.service caddy.service
python3 - <<'PY'
import pathlib,re,json
text=pathlib.Path('/etc/caddy/Caddyfile').read_text()
start=text.index('api.teacherdesk.top {')
body=text[start:]; depth=0; result=''
for char in body:
 result+=char
 if char=='{':depth+=1
 if char=='}':
  depth-=1
  if depth==0:break
print(json.dumps({'apiHasEncodeDirective':bool(re.search(r'\bencode\b',result))}))
PY
