set -eu
cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.before-tls-debug
{ printf '{\n debug\n}\n'; cat /etc/caddy/Caddyfile.before-tls-debug; } > /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl reload caddy
