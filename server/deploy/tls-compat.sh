set -eu
cp /etc/caddy/Caddyfile.before-tls-debug /etc/caddy/Caddyfile
python3 - <<'PY'
p='/etc/caddy/Caddyfile'
s=open(p).read().replace('api.teacherdesk.top {','api.teacherdesk.top {\n    tls {\n        protocols tls1.2 tls1.2\n    }')
open(p,'w').write(s)
PY
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl reload caddy
