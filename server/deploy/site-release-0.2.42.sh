set -eu
site=/var/www/teacherdesk
printf '%s\n' 'c4283afe608d8090a52f5ac5d7854021e413ac07d97f46e23c5c2b565c9b8299  /root/TeacherTimeManager-Setup-0.2.42.exe' '691a8249d80246da7c1c556341b67e242b7160fb204ba5611013bcfa446ff80a  /root/teacherdesk-index-0.2.42.html' | sha256sum -c -
cp -p "$site/index.html" /root/teacherdesk-index-before-0.2.42.html
install -m 644 /root/TeacherTimeManager-Setup-0.2.42.exe "$site/download/TeacherTimeManager-Setup-0.2.42.exe.tmp"
mv "$site/download/TeacherTimeManager-Setup-0.2.42.exe.tmp" "$site/download/TeacherTimeManager-Setup-0.2.42.exe"
install -m 644 /root/teacherdesk-index-0.2.42.html "$site/index.html.tmp"
mv "$site/index.html.tmp" "$site/index.html"
sha256sum "$site/download/TeacherTimeManager-Setup-0.2.42.exe"
systemctl is-active caddy.service teacher-time-cloud.service
curl -fsS https://teacherdesk.top/ | grep 'TeacherTimeManager-Setup-0.2.42.exe'
