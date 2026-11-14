set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq caddy
install -d -m 755 /var/www/teacherdesk/download
cat > /etc/caddy/Caddyfile <<'EOF'
teacherdesk.top {
    root * /var/www/teacherdesk
    encode gzip
    file_server
    header Strict-Transport-Security "max-age=31536000"
}

www.teacherdesk.top {
    redir https://teacherdesk.top{uri} permanent
}

api.teacherdesk.top {
    reverse_proxy 127.0.0.1:8080 {
        header_up X-Real-IP {remote_host}
    }
    header Strict-Transport-Security "max-age=31536000"
}
EOF
chmod 644 /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
install -d /etc/systemd/system/teacher-time-cloud.service.d
cat > /etc/systemd/system/teacher-time-cloud.service.d/proxy.conf <<'EOF'
[Service]
Environment=TRUST_PROXY=1
EOF
systemctl daemon-reload
systemctl restart teacher-time-cloud
systemctl enable caddy
systemctl restart caddy
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q 'Status: active'; then
    ufw allow 80/tcp
    ufw allow 443/tcp
fi
systemctl is-active caddy teacher-time-cloud
ss -lntp | grep -E ':(80|443|8080)\b'
journalctl -u caddy -n 15 --no-pager

