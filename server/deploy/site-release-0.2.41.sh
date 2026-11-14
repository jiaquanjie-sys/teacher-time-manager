set -eu
site=/var/www/teacherdesk
printf '%s\n' '94d13be0d6d2465b11ab1368e9544ef241c8dbb7f2efb73836948896850bd3e9  /root/TeacherTimeManager-Setup-0.2.41.exe' '8a32869da6c2fe0760228dfab5a433f69c700f9e6566a8acb5dfeb0273386948  /root/teacherdesk-index-0.2.41.html' | sha256sum -c -
cmp "$site/index.html" /root/teacherdesk-index-0.2.41.html >/dev/null 2>&1 || cp -p "$site/index.html" /root/teacherdesk-index-before-0.2.41.html
install -m 644 /root/TeacherTimeManager-Setup-0.2.41.exe "$site/download/TeacherTimeManager-Setup-0.2.41.exe.tmp"
mv "$site/download/TeacherTimeManager-Setup-0.2.41.exe.tmp" "$site/download/TeacherTimeManager-Setup-0.2.41.exe"
install -m 644 /root/teacherdesk-index-0.2.41.html "$site/index.html.tmp"
mv "$site/index.html.tmp" "$site/index.html"
sha256sum "$site/download/TeacherTimeManager-Setup-0.2.41.exe"
systemctl is-active caddy.service teacher-time-cloud.service
curl -fsS https://teacherdesk.top/ | grep 'TeacherTimeManager-Setup-0.2.41.exe'
