#!/usr/bin/env python3
"""Is there speech in a WAV file, or silence? Prints length and loudness.
   wavcheck.py FILE.wav...   (exit code = files without at least one second of sound)"""
import array, math, sys, wave
bad = 0
for p in sys.argv[1:]:
    try:
        with wave.open(p) as w:
            rate, ch, width, raw = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.readframes(w.getnframes())
        if width != 2: raise ValueError(f"{width * 8} bit")
        s = array.array("h", raw); step = rate * ch // 20                     # 50 ms
        loud = [math.sqrt(sum(x * x for x in s[i:i + step]) / step) for i in range(0, len(s) - step + 1, step)]
        voiced = sum(1 for x in loud if x > 300) / 20
        ok = voiced >= 1
        print(f"{'ok  ' if ok else 'FAIL'} {p.rsplit('/', 1)[-1]}: {len(s) / ch / rate:.1f} s at {rate} Hz, {voiced:.1f} s of it sound, loudest 50 ms {max(loud, default=0):.0f} of 32767")
    except (OSError, EOFError, ValueError, wave.Error) as e:
        ok = False; print(f"FAIL {p.rsplit('/', 1)[-1]}: {e}")
    bad += not ok
sys.exit(bad)
