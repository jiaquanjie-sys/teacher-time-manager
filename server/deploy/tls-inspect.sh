set -eu
systemctl is-active caddy teacher-time-cloud
cat /etc/caddy/Caddyfile
journalctl -u caddy -n 20 --no-pager
