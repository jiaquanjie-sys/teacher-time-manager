set -eu
cp /etc/caddy/Caddyfile.before-tls-debug /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl reload caddy
