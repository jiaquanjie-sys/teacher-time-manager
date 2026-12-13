set -eu
site=/var/www/teacherdesk
printf '%s\n' '218b4a08b287123dcdbd08927f9f73b32b1aaaa897f8cefb1bccbdccd0ee91f8  /root/TeacherTimeManager-Setup-0.2.44.exe' '8afccc6c6bcdf711f51b5217fd1de4a4f420af48af316415d029d6062984abf0  /root/teacherdesk-index-0.2.44.html' | sha256sum -c -
cp -p "$site/index.html" /root/teacherdesk-index-before-0.2.44.html
install -m 644 /root/TeacherTimeManager-Setup-0.2.44.exe "$site/download/TeacherTimeManager-Setup-0.2.44.exe.tmp"
mv "$site/download/TeacherTimeManager-Setup-0.2.44.exe.tmp" "$site/download/TeacherTimeManager-Setup-0.2.44.exe"
install -m 644 /root/teacherdesk-index-0.2.44.html "$site/index.html.tmp"
mv "$site/index.html.tmp" "$site/index.html"
sha256sum "$site/download/TeacherTimeManager-Setup-0.2.44.exe"
systemctl is-active caddy.service teacher-time-cloud.service
curl -fsS https://teacherdesk.top/ | grep 'TeacherTimeManager-Setup-0.2.44.exe'