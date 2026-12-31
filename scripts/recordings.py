"""Cut the public domain recordings into sleep loops and alarm sounds. Run by hand when a source changes; the results are committed.

    python3 scripts/recordings.py SOURCES

SOURCES holds the original files as name-id.mp3 (see SOUNDS.md) next to aria.flac and prelude.flac. Needs numpy and ffmpeg.
Loops go to App/Recordings/*.m4a. Alarm sounds go to Recordings/*.flac and are unpacked by scripts/build.sh, as iOS wants plain WAV.
"""
import re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import numpy as np
rate, loop, margin = 44100, 90, .25 # The app repeats exactly `loop` seconds, see LoopFile.
root = Path(__file__).parent.parent

def read(name, start=0, end=None, low=40, high=None):
    """Mono samples, with rumble below `low` and hiss above `high` taken out."""
    path = next(p for p in sources.iterdir() if p.stem.endswith(str(name)) and p.suffix in (".mp3", ".flac"))
    cut = f"highpass=f={low},highpass=f={low}" + (f",lowpass=f={high}" if high else "")
    x = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-af", cut, "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"], check=True, capture_output=True).stdout, np.float32).astype(float)
    return x[int(start*rate):int(end*rate) if end else None]
def join(parts, fade):
    """One after the other, each blended into the next at constant power."""
    n = int(fade*rate); ramp = np.sin(np.linspace(0, np.pi/2, n)); out = parts[0].copy()
    for p in parts[1:]:
        p = p.copy(); out[-n:] = out[-n:]*ramp[::-1] + p[:n]*ramp
        out = np.concatenate([out, p[n:]])
    return out
def seamless(x, seconds, fade):
    """`seconds` long, with what follows them blended into the beginning."""
    n, f = int(seconds*rate), int(fade*rate); assert len(x) >= n+f, (len(x)/rate, seconds, fade)
    ramp = np.sin(np.linspace(0, np.pi/2, f)); y = x[:n].copy(); y[:f] = y[:f]*ramp + x[n:n+f]*ramp[::-1]
    return y
def even(x, window=6, strength=.6):
    """Evens out slow changes in loudness, such as someone turning away from the microphone."""
    n = int(window*rate); power = smooth(x*x, n)
    level = np.sqrt(power+1e-12); return x*(np.median(level)/level)**strength
def smooth(x, n):
    c = np.cumsum(np.concatenate([[0], np.pad(x, (n//2, n-n//2), mode="reflect")])); return ((c[n:]-c[:-n])/n)[:len(x)]
def soften(x, limit=.5):
    """Rounds off single loud moments."""
    return limit*np.tanh(x/limit)
def level(x, target, top=.85):
    """Sets the loudness in LUFS. Peaks are rounded off rather than cut."""
    for _ in range(3):
        out = subprocess.run(["ffmpeg", "-hide_banner", "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-", "-af", "ebur128", "-f", "null", "-"], input=x.astype(np.float32).tobytes(), capture_output=True).stderr.decode()
        x = top*np.tanh(x*10**((target-float(re.findall(r"I:\s+(-?[\d.]+) LUFS", out)[-1]))/20)/top)
    return x
def noise(seconds, cut, seed=1):
    n = int(seconds*rate); f = np.fft.rfft(np.random.default_rng(seed).normal(size=n)); hz = np.fft.rfftfreq(n, 1/rate)
    x = np.fft.irfft(f/(1+(hz/cut)**4), n); return x/np.sqrt((x*x).mean())
def rms(x): return np.sqrt((x*x).mean())

def surf(): return seamless(read(578524, 4, 104), loop, 5)
def rain(): return seamless(even(read(528811, 10, 108)), loop, 4)
def roof(): return seamless(join([read(616530, 1, 87), read(616530, 30, 44)], 3), loop, 3)
def thunder(): return seamless(read(810880, 2, 106, low=30), loop, 8)
def stream(): return seamless(even(read(567730, 60, 160)), loop, 4)
def breeze(): return seamless(join([read(579250, 78, 153, low=60), read(579250, 25, 60, low=60)], 5), loop, 5)
def crickets():
    field = read(440574, 100, 196, low=300); near = read(568820, 1, 82, low=2500)
    x = field[:int(95*rate)]/rms(field); near = np.pad(near, (0, len(x)-len(near)))/rms(near); return seamless(x + .45*near, loop, 4)
def fire():
    # Two camp fires at once, over the low breath of the flames.
    a, b = read(588401, 10, 106, low=60), read(729396, 60, 156, low=60); a, b = soften(a/rms(a), 6), soften(b/rms(b), 6)
    n = min(len(a), len(b)); return seamless(a[:n] + .8*b[:n] + .5*noise(n/rate, 160)[:n], loop, 3)
def purr():
    one = even(read(424355, 1, 46, low=30), 3); return seamless(join([one, one, one], 2), loop, 2)
def fan(): return seamless(even(read(843484, 12, 110, low=90)), loop, 4)
def cabin(): return seamless(even(read(438972, 140, 236, low=45)), loop, 4)
def bowl():
    # One bowl, struck five times, sometimes a fourth lower. What still sounds at the end carries on at the start.
    hit = read(415141, 0, 48, low=60); n = loop*rate; x = np.zeros(n)
    for at, pitch, gain in ((0, 1, 1), (18, .75, .85), (36, 1, .9), (54, .75, .8), (72, 1.125, .6)):
        v = np.interp(np.arange(0, len(hit)-1, pitch), np.arange(len(hit)), hit)*gain; v[-rate*3:] *= np.linspace(1, 0, rate*3)
        np.add.at(x, (int(at*rate)+np.arange(len(v))) % n, v)
    return x
def piano():
    x = read("aria", low=30); x = x[:300*rate]; x = np.pad(x, (0, 300*rate-len(x))); return x
loops = dict(Surf=(surf, -22), Rain=(rain, -24), Roof=(roof, -24), Thunder=(thunder, -23), Stream=(stream, -24), Breeze=(breeze, -24), Crickets=(crickets, -27), Fire=(fire, -24), Purr=(purr, -23), Fan=(fan, -24), Cabin=(cabin, -24), Bowl=(bowl, -22), Piano=(piano, -20))

def bell(): x = read(675686, 13.4, 27.0, low=200); return np.tile(seamless(x, 13, .5), 2)
def clock(): x = read(522119, 22.6, 31.2, low=200); return np.tile(seamless(x, 8, .4), 3)
def birds():
    # Phrases of one blackbird, closer together than in the wild, over a summer morning.
    song = read(771263, low=700); e = smooth(np.abs(song), rate//5); loud = e > e.max()*.06; edges = np.flatnonzero(np.diff(loud.astype(int))); spans = []
    for a, b in zip(edges[::2], edges[1::2]):
        if spans and a-spans[-1][1] < rate*.8: spans[-1][1] = b
        else: spans.append([a, b])
    spans = [(max(0, a-rate//10), b+rate//5) for a, b in spans if b-a > rate*.6]; bed = seamless(read(195462, 10, 42, low=700), 28, 2)
    x, t = .22*bed/rms(bed)*rms(song[spans[0][0]:spans[0][1]]), int(.4*rate)
    for a, b in spans:
        v = song[a:b].copy(); f = rate//20; v[:f] *= np.linspace(0, 1, f); v[-f:] *= np.linspace(1, 0, f)
        if t+len(v) > len(x): break
        x[t:t+len(v)] += v; t += len(v)+int(.7*rate)
    print("  blackbird phrases:", len(spans)); return x
def rooster():
    a, b = read(443695, 0, 2.2, low=150), read(556913, 1.9, 4.5, low=150); a, b = a/np.abs(a).max(), b/np.abs(b).max(); f = rate//10
    for v in (a, b): v[-f:] *= np.linspace(1, 0, f)
    gap = np.zeros(int(1.3*rate)); return np.concatenate([a, gap, b, gap, a, gap, b, gap, a, gap, b, gap])[:int(29*rate)]
def windchime(): return seamless(read(644684, .3, 18.8, low=200), 17, 1.4)
def prelude():
    x = read("prelude", 0, 29, low=30); first = np.flatnonzero(np.abs(x) > .01)[0]; x = x[max(0, first-rate//20):]; f = 2*rate; x[-f:] *= np.linspace(1, 0, f)**2; return x
tones = dict(Bell=bell, Clock=clock, Birds=birds, Rooster=rooster, Windchime=windchime, Prelude=prelude)

def encode(x, path, *codec): subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-", *codec, "-map_metadata", "-1", str(path)], input=x.astype(np.float32).tobytes(), check=True)
def report(name, x):
    # A step at the seam much larger than any other would be heard as a click.
    step = np.abs(np.diff(x)); print(f"{name:10} {len(x)/rate:6.1f} s  peak {np.abs(x).max():.2f}  seam {abs(x[0]-x[-1])/np.percentile(step, 99.9):.2f}")
def make_loop(item):
    name, (draw, loudness) = item; x = level(draw(), loudness); m = int(margin*rate)
    encode(np.concatenate([x[-m:], x, x[:m]]), root/"App/Recordings"/(name+".m4a"), "-c:a", "aac", "-b:a", "112k"); return name, x
def make_tone(item):
    name, draw = item; x = level(draw(), -9); assert len(x) <= 29*rate
    encode(x, root/"Recordings"/(name+".flac"), "-c:a", "flac", "-sample_fmt", "s16"); return name, x
def make_melody(path):
    x = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"], check=True, capture_output=True).stdout, np.float32).astype(float)
    x = level(x, -10); encode(x, root/"Recordings"/(path.stem+".flac"), "-c:a", "flac", "-sample_fmt", "s16"); return path.stem, x

if __name__ == "__main__":
    sources = Path(sys.argv[1]); only = set(sys.argv[2:])
    (root/"App/Recordings").mkdir(exist_ok=True); (root/"Recordings").mkdir(exist_ok=True)
    pick = lambda d: [i for i in d.items() if not only or i[0] in only]
    with ThreadPoolExecutor(4) as pool:
        for r in pool.map(make_loop, pick(loops)): report(*r)
        for r in pool.map(make_tone, pick(tones)): report(*r)
        for r in pool.map(make_melody, [p for p in sorted((sources/"melodies").glob("*.wav")) if not only or p.stem in only]): report(*r)
