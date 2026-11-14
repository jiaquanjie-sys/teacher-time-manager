set -eu
python3 - <<'PY'
p='/etc/caddy/Caddyfile'
s=open('/etc/caddy/Caddyfile.before-tls-debug').read().replace('api.teacherdesk.top {','api.teacherdesk.top {\n    tls {\n        protocols tls1.2 tls1.2\n        ciphers TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256 TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256\n        curves secp256r1\n    }')
open(p,'w').write(s)
PY
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl reload caddy
