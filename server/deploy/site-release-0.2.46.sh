set -eu
site=/var/www/teacherdesk
printf '%s\n' 'bbf02efbe5fca38f7cb4331efe1df35040cc1928fe4b4f17247d5b7bce6b1089  /root/TeacherTimeManager-Setup-0.2.46.exe' '4c1ed86525e927821bb8bfd68f05f294b168e02f90aa8be616c0411d4d03b5d6  /root/teacherdesk-index-0.2.46.html' | sha256sum -c -
cp -p "$site/index.html" /root/teacherdesk-index-before-0.2.46.html
install -m 644 /root/TeacherTimeManager-Setup-0.2.46.exe "$site/download/TeacherTimeManager-Setup-0.2.46.exe.tmp"
mv "$site/download/TeacherTimeManager-Setup-0.2.46.exe.tmp" "$site/download/TeacherTimeManager-Setup-0.2.46.exe"
install -m 644 /root/teacherdesk-index-0.2.46.html "$site/index.html.tmp"
mv "$site/index.html.tmp" "$site/index.html"
sha256sum "$site/download/TeacherTimeManager-Setup-0.2.46.exe"
systemctl is-active caddy.service teacher-time-cloud.service
curl -fsS https://teacherdesk.top/ | grep 'TeacherTimeManager-Setup-0.2.46.exe'
