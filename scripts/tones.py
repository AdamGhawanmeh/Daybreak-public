"""Create the electronic alarm sounds, the steady noises and the silent keep-alive track. Everything else is recorded, see SOUNDS.md."""
import math, random, wave
from array import array
from multiprocessing import Pool
from pathlib import Path
dest = Path("App/Audio")
rate = 44100
tau = math.tau

def save(name, values, gain=1, rate=rate):
    samples = array("h", (round(32767*max(-1,min(1,gain*v))) for v in values))
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(samples.tobytes())

def alert(period, pitch, beeps):
    # Overtones between 2 and 4 kHz, where a phone speaker and the ear are strongest. Squeezed, so it stays loud all the way.
    for i in range(round(8/period)*round(period*rate)):
        phase, t = i/rate % period, tau*pitch*i/rate
        gate = max(max(0,min(1,(phase-at)*200,(at+long-phase)*80)) for at, long in beeps)
        yield 0.8 * gate * math.tanh(2.4*(0.55*math.sin(t) + 0.75*math.sin(3*t) + 0.35*math.sin(4*t)))
plain = {"Pulse": lambda: alert(1,880,[(0,0.16),(0.24,0.16),(0.48,0.24)]), "Beacon": lambda: alert(0.5,1040,[(0,0.38)]), "Silence": lambda: [0]*(3*rate//2)}

rng = random.Random(170)
noise = rng.random

# Sleep sounds. Each is rendered a little longer than its loop and the surplus is blended into the beginning, so the end runs
# into the start without a seam. Slow swells complete whole cycles within the loop. Dull sounds need fewer samples.
length, blend, low = 20, 1.5, 22050

def bed(name, voice, rate=rate, loudness=0.09):
    rng.seed(name) # The same sound no matter which process renders it.
    count, extra = int(length*rate), int(blend*rate)
    raw = [v for v,_ in zip(voice(rate),range(count+extra))]
    for i in range(extra):
        x = i/extra*math.pi/2
        raw[i] = raw[i]*math.sin(x) + raw[count+i]*math.cos(x)
    del raw[count:]
    mean = sum(raw)/count
    gain = loudness/math.sqrt(sum((v-mean)**2 for v in raw)/count)
    save(name, [v-mean for v in raw], gain, rate)

def swell(cycles, depth, turn=0):
    """A slow change in loudness, looked up in steps of 1/50 second."""
    table = [1 + depth*math.sin(tau*(cycles*i/(50*length)+turn)) for i in range(50*length+1)]
    return lambda seconds: table[int(seconds*50) % (50*length)]

def white(rate):
    while True: yield noise()-0.5
def dull(rate, cut):
    """Noise without the high part."""
    k = 1-math.exp(-tau*cut/rate); a = b = 0.0
    while True:
        a += k*(noise()-0.5-a); b += k*(a-b)
        yield b
def pink(rate):
    a = b = c = 0.0
    while True:
        w = noise()-0.5
        a = 0.99765*a + w*0.0990460; b = 0.963*b + w*0.2965164; c = 0.57*c + w*1.0526913
        yield a+b+c+w*0.1848
def brown(rate):
    a = 0.0
    while True:
        a = 0.996*a + noise()-0.5
        yield a
def ring(rate, pitch, q):
    """Noise around one pitch."""
    r = math.exp(-math.pi*pitch/q/rate); p = 2*r*math.cos(tau*pitch/rate); s = r*r; a = b = 0.0
    while True:
        a, b = p*a - s*b + noise()-0.5, a
        yield a*(1-r)
def heart(rate):
    # 60 beats a minute, two thumps each.
    beat = []
    for i in range(rate):
        t = i/rate
        beat.append(sum(g*math.sin(tau*(p*u - 18*u*u))*math.exp(-u*16)*min(1,u*120) for s,p,g in ((0.05,58,1),(0.36,70,0.7)) if (u := t-s) > 0))
    for i,a in enumerate(dull(rate,160)): yield beat[i % rate] + a*0.35
def drone(rate):
    # Every pitch completes whole cycles in the loop, and each fades on its own.
    voices = [(round(p*length)/length,g,swell(c,0.5,x)) for p,g,c,x in ((82.4,1,1,0),(123.5,0.7,2,0.2),(164.8,0.5,1,0.5),(165.4,0.35,3,0.7),(247.2,0.16,2,0.6))]
    size = 1024
    sine = [math.sin(tau*i/size) for i in range(size)]
    for i,a in enumerate(dull(rate,200)):
        t = i/rate
        yield sum(g*s(t)*sine[int(p*t*size) % size] for p,g,s in voices)*0.1 + a*0.12
beds = {
    "Noise": (white, rate, 0.07),
    "Pink": (pink, rate, 0.09),
    "Brown": (brown, low, 0.12),
    "Heartbeat": (heart, low, 0.1),
    "Drone": (drone, low, 0.09),
}

def tone(note): return 440 * 2 ** ((note-69)/12)

def play(seconds, events):
    """Events are (start, length, voice). A voice maps time since its start to a value. Tails wrap, so the loop has no gap."""
    n = round(seconds*rate)
    values = [0.0]*n
    for start, length, voice in events:
        first, count = round(start*rate), round(length*rate)
        for i in range(count):
            values[(first+i) % n] += voice(i/rate) * min(1,(count-i)/200)
    return values

def struck(f, parts, decay, gain=1):
    """A struck or plucked note: partials as (ratio, level), higher ones fading faster."""
    def voice(t):
        return gain*min(1,t*400)*sum(a*math.exp(-t*decay*(0.6+0.4*r))*math.sin(tau*f*r*t) for r,a in parts)
    return voice

def square(f, length, gain=0.5):
    return lambda t: gain*max(0,min(1,t*300,(length-t)*300))*sum(math.sin(tau*f*k*t)/k for k in (1,3,5))

def sweep(low, high, length, gain=1, wobble=0):
    def voice(t):
        x = min(1,t/length)
        phase = low*t + (high-low)*t*x/2 + wobble*math.sin(tau*28*t)
        return gain*math.sqrt(max(0,math.sin(math.pi*x)))*(math.sin(tau*phase)+0.35*math.sin(2*tau*phase))
    return voice

bell = [(1,1),(2.0,0.6),(2.76,0.45),(5.4,0.25)]
soft = [(1,1),(2,0.35),(3,0.12)]
wood = [(1,1),(3.9,0.35),(9.2,0.08)]

def groove():
    """Eight beats of 0.75 s behind the spoken words: drum, tick and a bass line."""
    events = []
    for b in range(8):
        t = b*0.75
        events += [(t,0.18,lambda t: math.exp(-t*22)*math.sin(tau*(58*t+3.2*(1-math.exp(-t*38))))),
                   (t+0.375,0.05,struck(6100,wood,90,0.25)), (t,0.05,struck(1800,wood,80,0.5)),
                   (t+0.01,0.4,struck(tone([45,45,41,41,48,48,43,43][b]),soft,5,0.6))]
    return events

def songs():
    return {
        "Groove": (6, groove()),
        "Digital": (4, [(b+k*0.13,0.08,square(2048,0.08)) for b in range(4) for k in range(4)]),
        "Arcade": (3.2, [(k*0.1,0.09,square(tone(n),0.09)) for k,n in enumerate([60,67,72,76,60,67,72,76,62,69,74,77,62,69,74,77,64,71,76,79,64,71,76,79,65,72,77,81,67,74,79,83])]),
        "Siren": (4, [(k*2,2,sweep(620,1500,2)) for k in range(2)]),
        "Buzzer": (3, [(k*0.75,0.5,square(f,0.5,g)) for k in range(4) for f,g in ((233,0.8),(311,0.6))]),
    }

def make(name):
    if name in plain: return save(name,plain[name]())
    if name in beds: return bed(name,*beds[name])
    values = play(*songs()[name])
    save(name,values,0.8/max(abs(v) for v in values))

if __name__ == "__main__":
    dest.mkdir(exist_ok=True)
    with Pool() as pool: pool.map(make,[*beds,*plain,*songs()],chunksize=1)
