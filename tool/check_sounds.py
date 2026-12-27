"""Every sound in the app must really be audible (31.0 shipped silent clips).

Decodes each file with ffmpeg and fails when one is silent or nearly silent.
"""
import array
import glob
import math
import subprocess
import sys

QUIET = 0.02  # peak, 0..1


def peak(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '1', '-ar', '22050', '-f', 's16le', '-'], capture_output=True, check=True).stdout
    a = array.array('h')
    a.frombytes(raw[: len(raw) // 2 * 2])
    return (max(max(a), -min(a)) / 32768 if a else 0.0), len(a) / 22050


bad = 0
for f in sorted(glob.glob('assets/sounds/**/*.*', recursive=True)):
    if not f.endswith(('.mp3', '.wav', '.ogg')):
        continue
    p, secs = peak(f)
    if '-v' in sys.argv:
        print(f'{p:.3f} {secs:5.2f}s {f}')
    if p < QUIET or math.isclose(secs, 0):
        print(f'::error::SILENT sound: {f} (peak {p:.4f}, {secs:.2f}s)')
        bad += 1
print('Sounds OK' if not bad else f'{bad} silent sound(s)')
sys.exit(1 if bad else 0)
