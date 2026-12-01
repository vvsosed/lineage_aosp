import re, subprocess, sys, time
DEV='localhost:5555'
def sh(c):
    return subprocess.run(['adb','-s',DEV,'shell',c],stdin=subprocess.DEVNULL,capture_output=True,text=True,timeout=60).stdout.replace('\r','')
def nodes():
    x=sh('su 0 rm -f /data/local/tmp/ui.xml; su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml 2>/dev/null')
    out=[]
    for m in re.finditer(r'<node ([^>]*)/?>', x):
        at=dict(re.findall(r'([a-z-]+)="([^"]*)"', m.group(1)))
        b=re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', at.get('bounds',''))
        if b and (at.get('text') or at.get('content-desc')):
            out.append((at.get('text',''), at.get('content-desc',''), at.get('resource-id','').split('/')[-1], tuple(int(v) for v in b.groups())))
    return out
def find(text, rid=None):
    for _ in range(4):
        for n in nodes():
            if (n[0]==text or n[1]==text) and (rid is None or n[2]==rid):
                return n
        time.sleep(1.5)
def centre(n):
    l,t,r,b=n[3]; return (l+r)//2,(t+b)//2
def tap(text, rid=None, wait=3):
    n=find(text, rid)
    if not n:
        print('NOT ON SCREEN:', text); return False
    x,y=centre(n); sh(f'input tap {x} {y}'); time.sleep(wait); return True
def press(text, rid=None, wait=2):
    n=find(text, rid)
    if not n:
        print('NOT ON SCREEN:', text); return False
    x,y=centre(n); sh(f'input touchscreen swipe {x} {y} {x} {y} 900'); time.sleep(wait); return True
def dump():
    for n in nodes(): print('   ', n)
def shot(path):
    with open(path,'wb') as f:
        f.write(subprocess.run(['adb','-s',DEV,'exec-out','screencap','-p'],stdin=subprocess.DEVNULL,capture_output=True).stdout)
if __name__=='__main__':
    for step in sys.argv[1:]:
        kind,_,arg=step.partition(':')
        if kind=='tap': tap(arg)
        elif kind=='press': press(arg)
        elif kind=='xy': sh('input tap '+arg.replace(',',' ')); time.sleep(2)
        elif kind=='dump': dump()
        elif kind=='shot': shot(arg)
        elif kind=='wait': time.sleep(float(arg))
