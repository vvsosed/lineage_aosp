#!/bin/bash
# ui.sh NAME: screenshot NAME.png and a list of the texts on the VM's screen with their boxes.
a() { adb -s localhost:5555 "$@" < /dev/null; }
a exec-out screencap -p > "$1.png"
a shell 'su 0 rm -f /data/local/tmp/ui.xml; su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml 2>/dev/null' > "$1.xml"
a shell 'dumpsys activity activities' | grep -E 'topResumedActivity' | head -1 | sed -E 's/.*u10 ([^ ]+) .*/top: \1/'
python3 -I - "$1.xml" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
for m in re.finditer(r'<node ([^>]*)/?>', s):
    at = dict(re.findall(r'([a-z-]+)="([^"]*)"', m.group(1)))
    if at.get('text') or (at.get('content-desc') and at.get('clickable') == 'true'):
        print(' ', repr(at.get('text')), repr(at.get('content-desc')), at.get('resource-id', '').split('/')[-1], at['bounds'])
PY
