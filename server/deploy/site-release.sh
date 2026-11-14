set -eu
site=/var/www/teacherdesk
stamp=$(date -u +%Y%m%d-%H%M%S)
backup=/etc/caddy/Caddyfile.before-site-$stamp

install -d -m 755 "$site/download"
tar -xf /root/teacher-time-site-release.tar -C "$site"
chmod 644 "$site/index.html"
install -m 644 /root/TeacherTimeManager-Setup-0.2.33.exe "$site/download/TeacherTimeManager-Setup-0.2.33.exe"
install -m 644 /root/TeacherTimeManager-Android-0.2.23.apk "$site/download/TeacherTimeManager-Android-0.2.23.apk"

cp /etc/caddy/Caddyfile "$backup"
restore_caddy() { trap - EXIT; cp "$backup" /etc/caddy/Caddyfile; caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile && systemctl reload caddy || true; }
trap restore_caddy EXIT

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
systemctl reload caddy

ok=0
for attempt in 1 2 3 4 5 6 7 8; do
  if curl -fsS --max-time 20 https://teacherdesk.top/ | grep -q '2026167639' && test "$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' https://www.teacherdesk.top/)" = 301; then
    ok=1; break
  fi
  sleep 3
done
test "$ok" = 1
test "$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -I https://teacherdesk.top/download/TeacherTimeManager-Setup-0.2.33.exe)" = 200
test "$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -I https://teacherdesk.top/download/TeacherTimeManager-Android-0.2.23.apk)" = 200
curl -fsS --max-time 20 https://api.teacherdesk.top/health
systemctl is-active caddy teacher-time-cloud
trap - EXIT
printf '\nSite live: https://teacherdesk.top\nCaddy backup: %s\n' "$backup"
