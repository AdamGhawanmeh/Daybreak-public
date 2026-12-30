"""Create the original alarm sounds, loopable sleep sounds and the silent keep-alive track."""
import math, random, wave
from array import array
from multiprocessing import Pool
from pathlib import Path
dest = Path("App/Audio")
rate = 22050
tau = math.tau

def save(name, values, gain=1, rate=rate):
    samples = array("h", (round(32767*max(-1,min(1,gain*v))) for v in values))
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(samples.tobytes())

def alert(period, pitch):
    for i in range(8*rate):
        phase = i/rate % period
        yield 0.48 * max(0,min(1,phase*90,(0.26-phase)*40)) * math.sin(tau*pitch*i/rate)
plain = {"Pulse": lambda: alert(0.45,860), "Beacon": lambda: alert(1.1,540), "Silence": lambda: [0]*(8*rate)}

rng = random.Random(170)
noise = rng.random

# Sleep sounds. Each is rendered a little longer than its loop and the surplus is blended into the beginning, so the end runs
# into the start without a seam. Slow swells complete whole cycles within the loop. Dull sounds need fewer samples.
length, blend, low = 12, 1.5, 11025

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
def drops(rate, per_second, pitches, decay, start=0.0):
    """Many short falling tones at random moments."""
    live, chance, i = [], per_second/rate, 0
    while True:
        if noise() < chance:
            live.append([0.0, tau*rng.uniform(*pitches)/rate, rng.uniform(0.2,1)])
        v = 0.0
        for d in live:
            d[0] += d[1]; d[1] *= 1+start/rate; d[2] *= decay
            v += math.sin(d[0])*d[2]
        i += 1
        if i % 256 == 0: live = [d for d in live if d[2] > 0.004]
        yield v
def surf(rate):
    near, far = swell(1,0.28), swell(2,0.16,0.3)
    for i,(a,b) in enumerate(zip(dull(rate,420),dull(rate,1500))):
        t = i/rate
        yield a*near(t) + b*0.55*near(t+0.7)*far(t)
def breeze(rate):
    slow, quick = swell(1,0.22,0.1), swell(3,0.14)
    for i,(a,b) in enumerate(zip(dull(rate,300),ring(rate,420,3))):
        yield (a + b*0.5*quick(i/rate))*slow(i/rate)
def rain(rate):
    for a,b,c in zip(white(rate),dull(rate,900),drops(rate,45,(1400,4200),0.994)):
        yield a*0.22 + b*0.6 + c*0.035
def roof(rate):
    for a,b in zip(dull(rate,700),drops(rate,70,(260,900),0.985)):
        yield a + b*0.09
def stream(rate):
    for a,b,c in zip(dull(rate,1100),drops(rate,26,(420,1300),0.9975,5.0),dull(rate,260)):
        yield a*0.5 + b*0.03 + c*0.5
def fan(rate):
    # Four blades at 6 turns a second.
    turn = [1+0.12*math.sin(tau*24*i/rate) for i in range(rate//24*24)]
    size = len(turn)
    for i,(a,b) in enumerate(zip(dull(rate,520),ring(rate,118,14))):
        yield (a + b*0.25)*turn[i % size]
def cabin(rate):
    for a,b,c in zip(brown(rate),ring(rate,96,18),dull(rate,900)):
        yield a*0.08 + b*0.5 + c*0.5
def fire(rate):
    crack = 0.0
    glow = swell(2,0.18)
    for i,(a,b) in enumerate(zip(dull(rate,240),white(rate))):
        if noise() < 9/rate: crack = rng.uniform(0.1,0.7)
        crack *= 0.993
        yield a*glow(i/rate) + b*(crack*crack + 0.03)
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
def crickets(rate):
    # Three insects, each with its own pitch and rhythm.
    chirps = ((3350,1.0,0.0,1),(3710,0.8,0.31,0.6),(3020,1.2,0.62,0.45))
    sing = []
    for i in range(length*rate):
        t = i/rate; v = 0.0
        for pitch,period,shift,g in chirps:
            u = (t+shift) % period
            if u < 0.36: v += g*math.sin(tau*pitch*t)*max(0,math.sin(tau*u/0.045))**2*math.sin(math.pi*u/0.36)
        sing.append(v)
    for i,a in enumerate(dull(rate,500)): yield sing[i % len(sing)]*0.02 + a*0.45

beds = {
    "Noise": (white, rate, 0.07),
    "Pink": (pink, rate, 0.09),
    "Brown": (brown, low, 0.12),
    "Rain": (rain, rate, 0.09),
    "Roof": (roof, low, 0.09),
    "Surf": (surf, low, 0.1),
    "Stream": (stream, rate, 0.09),
    "Breeze": (breeze, low, 0.1),
    "Fan": (fan, low, 0.1),
    "Cabin": (cabin, low, 0.11),
    "Fire": (fire, rate, 0.09),
    "Heartbeat": (heart, low, 0.1),
    "Drone": (drone, low, 0.09),
    "Crickets": (crickets, rate, 0.05),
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
    chirps = random.Random(4)
    pad = lambda f: (lambda t: 0.5*max(0,math.sin(math.pi*min(1,t/4.8)))*(math.sin(tau*f*t)+0.4*math.sin(tau*f*1.003*t)+0.2*math.sin(tau*f*2*t)))
    brass = lambda f,l: (lambda t: 0.4*max(0,min(1,t*40,(l-t)*30))*sum(math.sin(tau*f*k*t)/k**1.3 for k in range(1,6)))
    line = [(0,.3,67),(.4,.15,67),(.6,.15,67),(.8,.7,72),(1.6,.35,72),(2,.35,76),(2.4,.7,79),(3.2,.3,76),(3.6,.15,76),(3.8,.15,76),(4,.7,77),(4.8,.35,74),(5.2,.35,71),(5.6,.7,72)]
    crow = [(0,.22,520,760),(.28,.2,700,820),(.52,.24,760,980),(.8,.95,1020,560)]
    return {
        "Groove": (6, groove()),
        "Bell": (4, [(k*0.09,0.5,struck(1244,bell,9)) for k in range(22)] + [(k*0.09+2.4,0.3,struck(1244,bell,9,0.8)) for k in range(12)]),
        "Clock": (4, [(k*0.5,0.2,struck(2100 if k%2 else 1700,wood,60,0.6)) for k in range(4)] + [(2+k*0.062,0.25,struck(1650 if k%2 else 1850,bell,16)) for k in range(30)]),
        "Digital": (4, [(b+k*0.13,0.08,square(2048,0.08)) for b in range(4) for k in range(4)]),
        "Harp": (9.6, [(k*0.3,2.6,struck(tone(n),soft,1.9)) for k,n in enumerate([60,64,67,71,72,76,79,83, 57,60,64,69,72,76,81,84, 53,57,60,65,69,72,77,81, 55,59,62,67,71,74,79,83])]),
        "Birds": (9, [(s+k*0.16,0.13,sweep(chirps.uniform(2300,3000),chirps.uniform(3300,4400),0.13,0.7,chirps.choice([0,1.2]))) for s in (0.2,1.5,2.3,3.9,4.6,6.1,7.2) for k in range(chirps.randint(2,6))]),
        "Chimes": (9, [(k*0.75,3.4,struck(tone(n),bell,1.6,0.7)) for k,n in enumerate([84,79,86,81,88,79,83,86,81,91,84,88])]),
        "Glow": (16, [(b*4,4.8,pad(tone(n))) for b,chord in enumerate([(57,64,69,73),(54,61,66,69),(50,57,62,66),(52,59,64,68)]) for n in chord] + [(b*2+1,2.4,struck(tone(n),soft,2,0.6)) for b,n in enumerate([81,76,78,73,74,78,76,80])]),
        "Marimba": (4.8, [(k*0.15,0.7,struck(tone(n),wood,7)) for k,n in enumerate([72,0,76,79,0,76,72,0,74,0,77,81,0,77,74,0,76,0,79,83,0,79,76,0,77,79,81,83,84,0,84,0]) if n]),
        "March": (6.4, [(s,l,brass(tone(n),l)) for s,l,n in line] + [(k*0.4,0.12,struck(180,wood,30,0.9)) for k in range(16)]),
        "Arcade": (3.2, [(k*0.1,0.09,square(tone(n),0.09)) for k,n in enumerate([60,67,72,76,60,67,72,76,62,69,74,77,62,69,74,77,64,71,76,79,64,71,76,79,65,72,77,81,67,74,79,83])]),
        "Siren": (4, [(k*2,2,sweep(620,1500,2)) for k in range(2)]),
        "Buzzer": (3, [(k*0.75,0.5,square(f,0.5,g)) for k in range(4) for f,g in ((233,0.8),(311,0.6))]),
        "Rooster": (4.4, [(b+s,l,sweep(f0*k,f1*k,l,1/k**0.7,3)) for b in (0.1,2.3) for s,l,f0,f1 in crow for k in (1,2,3)]),
    }

def make(name):
    if name in plain: return save(name,plain[name]())
    if name in beds: return bed(name,*beds[name])
    values = play(*songs()[name])
    save(name,values,0.8/max(abs(v) for v in values))

if __name__ == "__main__":
    dest.mkdir(exist_ok=True)
    with Pool() as pool: pool.map(make,[*beds,*plain,*songs()],chunksize=1)
