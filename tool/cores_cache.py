#!/usr/bin/env python3
"""Native core cache (v2.29.4). The four libretro cores are only rebuilt when their inputs change: the patch,
glue and pinned-source notes in tool/<core>/ (README holds the upstream commit and build flags). Otherwise the
.so files already in android/app/src/main/jniLibs are reused. This checks both sides against tool/cores.lock.json.

  python3 tool/cores_cache.py check    # exit 0 = reuse cached .so files; exit 1 = rebuild needed (lists which)
  python3 tool/cores_cache.py record   # after a deliberate rebuild: write the new input and .so hashes
"""
import hashlib, json, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORES = {'mgba': 'tool/mgba_link', 'bsnes': 'tool/bsnes_netplay', 'clownmdemu': 'tool/clownmdemu', 'pcsx_rearmed': 'tool/pcsx_rearmed'}
LIB = 'android/app/src/main/jniLibs/arm64-v8a/lib%s_libretro.so'
LOCK = os.path.join(ROOT, 'tool/cores.lock.json')

def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''): h.update(b)
    return h.hexdigest()

def inputs(d):
    h = hashlib.sha256()
    for dp, _, fs in sorted(os.walk(os.path.join(ROOT, d))):
        for f in sorted(fs):
            p = os.path.join(dp, f); h.update(os.path.relpath(p, ROOT).encode()); h.update(sha(p).encode())
    return h.hexdigest()

def now():
    return {c: {'inputs': inputs(d), 'so': sha(os.path.join(ROOT, LIB % c))} for c, d in CORES.items()}

if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'check'
    cur = now()
    if cmd == 'record':
        json.dump(cur, open(LOCK, 'w'), indent=1, sort_keys=True); print('recorded', ', '.join(cur)); sys.exit(0)
    lock = json.load(open(LOCK)) if os.path.exists(LOCK) else {}
    stale = [c for c in CORES if lock.get(c, {}).get('inputs') != cur[c]['inputs']]
    bad = [c for c in CORES if c not in stale and lock.get(c, {}).get('so') != cur[c]['so']]
    for c in CORES: print('%-13s %s' % (c, 'REBUILD (inputs changed)' if c in stale else 'CACHED .so CHANGED' if c in bad else 'reuse cached .so'))
    sys.exit(1 if stale or bad else 0)
