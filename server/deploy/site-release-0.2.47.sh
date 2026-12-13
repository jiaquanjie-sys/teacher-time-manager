set -eu
site=/var/www/teacherdesk
printf '%s\n' 'b247ee31c73ad473befde296c7c8e4a0ade00fb249c82202ab058b198ea4fc44  /root/TeacherTimeManager-Setup-0.2.47.exe' '3a17cd5bd9dcab8497b89e4ba5b2219ca340c77718654c61421bb66db263e826  /root/teacherdesk-index-0.2.47.html' | sha256sum -c -
cp -p "$site/index.html" /root/teacherdesk-index-before-0.2.47.html
install -m 644 /root/TeacherTimeManager-Setup-0.2.47.exe "$site/download/TeacherTimeManager-Setup-0.2.47.exe.tmp"
mv "$site/download/TeacherTimeManager-Setup-0.2.47.exe.tmp" "$site/download/TeacherTimeManager-Setup-0.2.47.exe"
install -m 644 /root/teacherdesk-index-0.2.47.html "$site/index.html.tmp"
mv "$site/index.html.tmp" "$site/index.html"
sha256sum "$site/download/TeacherTimeManager-Setup-0.2.47.exe"
systemctl is-active caddy.service teacher-time-cloud.service
curl -fsS https://teacherdesk.top/ | grep 'TeacherTimeManager-Setup-0.2.47.exe'
test "$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -I https://teacherdesk.top/download/TeacherTimeManager-Setup-0.2.47.exe)" = 200
