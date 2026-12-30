"""Create the original alarm sounds, loopable noise beds and the silent keep-alive track."""
import math, random, wave
from array import array
from multiprocessing import Pool
from pathlib import Path
dest = Path("App/Audio")
rate = 22050
tau = math.tau
beds = ("Pulse","Beacon","Noise","Surf","Breeze","Silence")

def save(name, values, gain):
    samples = array("h", (round(32767*gain*v) for v in values))
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(samples.tobytes())

def bed(name):
    rng, low, values = random.Random(170), 0.0, []
    for i in range(8*rate):
        t = i/rate
        if name in ("Surf","Breeze"):
            low = 0.92*low + 0.08*rng.uniform(-1,1)
            v = low*(0.44 + 0.28*math.sin(tau*t/8)) if name=="Surf" else low*0.5
        elif name=="Silence":
            v = 0
        elif name=="Noise":
            v = rng.uniform(-0.18,0.18)
        else:
            phase = t % (0.45 if name=="Pulse" else 1.1)
            edge = max(0,min(1,phase*90,(0.26-phase)*40))
            v = 0.48 * edge * math.sin(tau*(860 if name=="Pulse" else 540)*t)
        values.append(v)
    return values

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
    if name in beds: return save(name,bed(name),1)
    values = play(*songs()[name])
    save(name,values,0.8/max(abs(v) for v in values))

if __name__ == "__main__":
    dest.mkdir(exist_ok=True)
    with Pool() as pool: pool.map(make,list(beds)+list(songs()),chunksize=1)
