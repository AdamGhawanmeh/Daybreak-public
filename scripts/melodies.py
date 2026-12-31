"""Original melodies for the alarm sounds, played on the recorded instruments of VSCO 2 Community Edition (CC0).
Usage: python3 scripts/melodies.py SAMPLES OUT   SAMPLES holds the library's WAV files with "/" written as "__". See SOUNDS.md.
The results are committed in App/Recordings, so building the app does not run this. Needs numpy and ffmpeg."""
import re, subprocess, sys
from pathlib import Path
import numpy as np
rate = 44100
STEP = dict(C=0, D=2, E=4, F=5, G=7, A=9, B=11)
def midi(name):
    m = re.fullmatch(r"([A-G])(#?)(\d)", name); return 12*(int(m[3])+1) + STEP[m[1]] + bool(m[2])

class Instrument:
    """`octave` corrects the library's names. `tune` is what is left, in half steps."""
    def __init__(self, folder, pattern, octave=1, tune=0, attack=.002):
        self.notes, self.attack = {}, attack
        for p in sorted(folder.glob(pattern)):
            name = re.search(r"_([A-G]#?\d)_", p.name) or re.search(r"_([A-G]#?\d)\.", p.name)
            self.notes.setdefault(midi(name[1])+12*octave, (p, tune))
        self.cache = {}
    def play(self, note, seconds, release=.3):
        base = min(self.notes, key=lambda n: abs(n-note)); path, tune = self.notes[base]
        if path not in self.cache:
            raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"], capture_output=True, check=True).stdout
            x = np.frombuffer(raw, np.float32); loud = np.abs(x); start = max(0, int(np.argmax(loud > loud.max()*.05))-60)
            x = x[start:]; self.cache[path] = x/np.sqrt(np.mean(x[:rate//2]**2))*.1
        x = self.cache[path]; speed = 2**((note-base-tune)/12); count = min(int((seconds+release)*rate), int((len(x)-2)/speed))
        out = np.interp(np.arange(count)*speed, np.arange(len(x)), x)
        fade = min(int(release*rate), count); out[count-fade:] *= np.cos(np.linspace(0, np.pi/2, fade))**2
        a = max(1, int(self.attack*rate)); out[:a] *= np.linspace(0, 1, a)
        return out

class Loop:
    """A round of music. What rings on past the end is carried into the beginning, so it repeats without a seam."""
    def __init__(self, beats, tempo): self.beat = 60/tempo; self.n = int(beats*self.beat*rate); self.x = np.zeros((self.n, 2))
    def add(self, sound, beat, level=1, pan=0):
        at = int(beat*self.beat*rate); where = (at+np.arange(len(sound))) % self.n; angle = (pan+1)*np.pi/4
        for side, gain in ((0, np.cos(angle)), (1, np.sin(angle))): np.add.at(self.x[:, side], where, sound*level*gain*1.41)
    def room(self, wet=.18, seconds=1.6):
        rng = np.random.default_rng(4); t = np.arange(int(seconds*rate))/rate; ir = np.zeros((self.n, 2)); m = min(self.n, len(t))
        for side in (0, 1):
            noise = rng.standard_normal(len(t)); noise = np.convolve(noise, np.ones(6)/6, "same")*np.exp(-t*6.9/seconds); noise[:int(.012*rate)] = 0; ir[:m, side] = noise[:m]/np.sqrt((noise**2).sum())
        tail = np.fft.irfft(np.fft.rfft(self.x, axis=0)*np.fft.rfft(ir, axis=0), self.n, axis=0); self.x = self.x+wet*tail; return self
    def done(self, loud=.16):
        x = self.x-self.x.mean(0); x *= loud/np.sqrt((x**2).mean())
        return .92*np.tanh(x/.92) # Rounds off the peaks instead of cutting them.

def harp(v):
    """Broken chords that rise and fall, with a slow tune on top."""
    h = Instrument(v, "Strings__Harp__*.wav", 0, -.08); p = Loop(32, 84); rng = np.random.default_rng(2)
    chords = [("C2", "G2", "E3", "B3", "D4", "G4"), ("A1", "E2", "C3", "G3", "B3", "E4"), ("F1", "C2", "A2", "E3", "G3", "C4"), ("G1", "D2", "B2", "E3", "A3", "D4")]*2
    tune = ["E5", None, "G5", None, "D5", None, "C5", None, "A4", None, "C5", None, "B4", None, "D5", None, "G5", None, "B5", None, "A5", None, "G5", "E5", "F5", None, "E5", "C5", "D5", None, None, None]
    for bar, chord in enumerate(chords):
        for i, k in enumerate((0, 1, 2, 3, 4, 5, 3, 2)): p.add(h.play(midi(chord[k])+12, 3.2, 1.2), bar*4+i*.5+rng.uniform(0, .015), .5+.12*(k == 0)+rng.uniform(-.04, .04), (k-2.5)*.16)
    for i, n in enumerate(tune):
        if n: p.add(h.play(midi(n), 3, 1.5), i, .72, .25)
    return p.room(.22, 2.2).done(.17)
def glow(v):
    """Strings that open slowly, a flute, and single harp notes like light on water."""
    c = Instrument(v, "Strings__Cello Section__susvib__*_v1_1.wav", 1, 0, .9); s = Instrument(v, "Strings__Violin Section__susVib__*.wav", 1, -.03, 1.2); f = Instrument(v, "Woodwinds__Flute__susvib__*_v1_1.wav", 1, 0, .12); h = Instrument(v, "Strings__Harp__*.wav", 0, -.08)
    p = Loop(32, 72); chords = [("D2", "A2", "F#4", "A4"), ("B2", "F#3", "D4", "F#4"), ("G2", "D3", "B3", "D4"), ("A2", "E3", "C#4", "E4")]*2
    for bar, ch in enumerate(chords):
        for i, n in enumerate(ch): p.add((c if i < 2 else s).play(midi(n)+(0 if i < 2 else 12), 3.6, 2), bar*4, (.62, .5, .3, .3)[i], (-.2, .2, -.45, .45)[i])
    for beat, n, long in ((4, "F#5", 3), (7, "E5", 1), (8, "D5", 4), (12, "E5", 2), (14, "A5", 2), (16, "F#5", 3), (19, "A5", 1), (20, "B5", 3.5), (24, "A5", 2), (26, "G5", 2), (28, "E5", 3.5)): p.add(f.play(midi(n), long*p.beat*.95, .45), beat, .46, -.12)
    for i in range(32):
        ch = chords[i//4]; p.add(h.play(midi(ch[(i*3) % 4])+(12 if i % 4 < 2 else 24), 2.5, 1.3), i+.5, .3, .5 if i % 2 else -.5)
    return p.room(.34, 2.8).done(.16)
def chimes(v):
    g = Instrument(v, "Percussion__Glock__*.wav", 1, .12); p = Loop(32, 80)
    for i, (b, n) in enumerate(((0, "G5"), (1, "D6"), (1.5, "B5"), (3, "E6"), (4, "D6"), (5.5, "A5"), (6, "B5"), (8, "E5"), (9, "B5"), (9.5, "G5"), (11, "D6"), (12, "A5"), (13.5, "G5"), (14, "D5"), (16, "G5"), (17, "D6"), (17.5, "G6"), (19, "E6"), (20, "D6"), (21.5, "B5"), (22, "D6"), (24, "C6"), (25, "E6"), (25.5, "G6"), (27, "D6"), (28, "B5"), (29.5, "A5"), (30, "G5"))):
        p.add(g.play(midi(n), 5, 1.5), b, .8 if b % 4 == 0 else .55, np.sin(i*1.7)*.5); p.add(g.play(midi(n)+12 if midi(n) < 86 else midi(n), 3, 1), b+.02, .13, -np.sin(i*1.7)*.6)
    return p.room(.3, 3).done(.14)
def marimba(v):
    m = Instrument(v, "Percussion__Marimba__*.wav", 1, .02); p = Loop(32, 126)
    bass = ("D3", "D3", "B2", "B2", "G2", "G2", "A2", "A2"); riff = [(0, "D5"), (.75, "F#5"), (1.5, "A5"), (2, "F#5"), (2.75, "E5"), (3.5, "D5")], [(0, "B4"), (.75, "D5"), (1.5, "F#5"), (2, "A5"), (2.75, "F#5"), (3.5, "E5")], [(0, "G4"), (.75, "B4"), (1.5, "D5"), (2, "G5"), (2.75, "F#5"), (3.5, "D5")], [(0, "E5"), (.75, "A5"), (1.5, "C#5"), (2, "E5"), (2.5, "F#5"), (3, "G5"), (3.5, "A5")]
    for bar in range(8):
        for b, o in ((0, 0), (1.5, 0), (2.5, 12), (3, 0)): p.add(m.play(midi(bass[bar])+o, 1, .3), bar*4+b, .8, -.25)
        for b, n in riff[bar//2]: p.add(m.play(midi(n)+(12 if bar % 2 and b == 1.5 else 0), .9, .4), bar*4+b, .78 if b in (0, 2) else .62, .25)
        for b in (.5, 1, 2.25, 3.25): p.add(m.play(midi(riff[bar//2][0][1])+7, .4, .2), bar*4+b, .2, .6)
    return p.room(.12, .9).done(.21)
def march(v):
    t = Instrument(v, "Brass__Trumpet__stac__*.wav", 1, .02); z = Instrument(v, "Strings__Cello Section__pizzT__*[A-G][1-3]_v2*.wav", 1, .04); p = Loop(32, 116)
    def drum(name):
        raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(next(v.glob(f"*drum3_marching__snare3_{name}.wav"))), "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"], capture_output=True, check=True).stdout; x = np.frombuffer(raw, np.float32); return x/np.abs(x).max()*.5
    hard, soft = drum("f_1"), drum("p_2")
    for bar, (root, fifth) in enumerate((("C3", "G2"), ("F2", "C3"), ("G2", "D3"), ("C3", "G2"), ("A2", "E3"), ("D3", "A2"), ("G2", "D3"), ("C3", "G2"))):
        for b, n in ((0, root), (2, fifth)): p.add(z.play(midi(n), 1, .3), bar*4+b, .95, -.2)
        for b, d, l in ((0, hard, .3), (1, soft, .4), (1.5, soft, .3), (2, hard, .3), (3, soft, .4), (3.25, soft, .22), (3.5, soft, .3), (3.75, soft, .22)): p.add(d, bar*4+b, l, .3)
    tune = "0 G4 .5 G4 1 C5 2 E5 3 G5 3.5 E5 4 F5 5 A5 6 G5 7 F5 8 D5 8.5 D5 9 G5 10 B4 11 D5 11.5 G5 12 E5 13 C5 14 E5 15 G4 15.5 G4 16 A4 16.5 C5 17 E5 18 A5 19 G5 20 F5 20.5 E5 21 D5 22 F5 23 A5 24 G5 24.5 F5 25 D5 26 B4 27 D5 27.5 F5 28 E5 29 G5 30 C6 31 G4".split()
    for b, n in zip(tune[::2], tune[1::2]): p.add(t.play(midi(n), .5, .15), float(b), .7, .05); p.add(t.play(midi(n)-(4 if n[0] in "EBA" else 3), .4, .15), float(b), .3, .4)
    return p.room(.16, 1.1).done(.21)
def stroll(v):
    """Plucked bass and a xylophone out for a walk."""
    z = Instrument(v, "Strings__Cello Section__pizzT__*[A-G][1-3]_v2*.wav", 1, .04); x = Instrument(v, "Percussion__Xylo__*.wav", 1, .14); f = Instrument(v, "Woodwinds__Flute__susvib__*_v1_1.wav", 1, 0, .03); p = Loop(32, 108)
    for bar, notes in enumerate(("F2 C3 A2 C3", "D3 A2 F2 A2", "G2 D3 B2 D3", "C3 G2 E3 G2", "F2 A2 C3 A2", "A#2 F2 D3 F2", "G2 A#2 C3 E3", "F2 C3 F2 C3")):
        for i, n in enumerate(notes.split()): p.add(z.play(midi(n), .8, .25), bar*4+i, .9 if i % 2 == 0 else .7, -.25)
    tune = "0 C5 .67 F5 1 A5 2 G5 2.67 F5 3 A5 4 D5 4.67 F5 5 A5 6 D6 8 B4 8.67 D5 9 G5 10 F5 10.67 G5 11 B5 12 C6 13 G5 14 E5 16 A5 16.67 G5 17 F5 18 C5 18.67 F5 19 A5 20 A#5 20.67 A5 21 G5 22 F5 24 G5 24.67 A5 25 A#5 26 C6 26.67 A#5 27 G5 28 F5 28.67 A5 29 C6 30 F6".split()
    for b, n in zip(tune[::2], tune[1::2]): p.add(x.play(midi(n), .8, .3), float(b), .62, .25)
    for b, n, long in ((16, "C5", 2), (18, "A4", 2), (20, "D5", 2), (22, "F5", 2), (24, "E5", 2), (26, "G5", 2), (28, "F5", 3)): p.add(f.play(midi(n), long*p.beat*.9, .3), b, .34, -.35)
    return p.room(.15, 1).done(.2)
melodies = dict(Harp=harp, Glow=glow, Chimes=chimes, Marimba=marimba, March=march, Stroll=stroll)

if __name__ == "__main__":
    samples, out = Path(sys.argv[1]), Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
    for name, make in melodies.items():
        x = make(samples); assert len(x)/rate < 29.5, name
        # iOS plays alert sounds only as uncompressed audio of at most 30 seconds.
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "2", "-i", "-", "-ac", "1", "-c:a", "pcm_s16le", str(out/f"{name}.wav")], input=x.astype(np.float32).tobytes(), check=True)
        print(name, f"{len(x)/rate:.1f}s peak {np.abs(x).max():.2f}")
