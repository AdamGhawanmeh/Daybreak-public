"""Create short original, nonmusical alerts, loopable sleep sounds and the silent keep-alive track."""
import math, random, wave
from array import array
from pathlib import Path
dest = Path("App/Audio")
dest.mkdir(exist_ok=True)
rate = 22050
rng = random.Random(170)
noise = rng.random

def save(name, samples, rate=rate):
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(array("h",[round(32767*max(-1,min(1,v))) for v in samples]).tobytes())

def alert(period, pitch):
    for i in range(8*rate):
        phase = i/rate % period
        edge = max(0,min(1,phase*90,(0.26-phase)*40))
        yield 0.48 * edge * math.sin(math.tau*pitch*i/rate)
save("Pulse", alert(0.45,860))
save("Beacon", alert(1.1,540))
save("Silence", [0]*(8*rate))

# Sleep sounds. Each is rendered a little longer than its loop and the surplus is blended into the beginning, so the end runs
# into the start without a seam. Slow swells complete whole cycles within the loop. Dull sounds need fewer samples.
length, blend, low = 12, 1.5, 11025

def bed(name, voice, rate=rate, loudness=0.09):
    count, extra = int(length*rate), int(blend*rate)
    raw = [v for v,_ in zip(voice(rate),range(count+extra))]
    for i in range(extra):
        x = i/extra*math.pi/2
        raw[i] = raw[i]*math.sin(x) + raw[count+i]*math.cos(x)
    del raw[count:]
    mean = sum(raw)/count
    gain = loudness/math.sqrt(sum((v-mean)**2 for v in raw)/count)
    save(name, [(v-mean)*gain for v in raw], rate)

def swell(cycles, depth, turn=0):
    """A slow change in loudness, looked up in steps of 1/50 second."""
    table = [1 + depth*math.sin(math.tau*(cycles*i/(50*length)+turn)) for i in range(50*length+1)]
    return lambda seconds: table[int(seconds*50) % (50*length)]

def white(rate):
    while True: yield noise()-0.5
def dull(rate, cut):
    """Noise without the high part."""
    k = 1-math.exp(-math.tau*cut/rate); a = b = 0.0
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
    r = math.exp(-math.pi*pitch/q/rate); p = 2*r*math.cos(math.tau*pitch/rate); s = r*r; a = b = 0.0
    while True:
        a, b = p*a - s*b + noise()-0.5, a
        yield a*(1-r)
def drops(rate, per_second, pitches, decay, start=0.0):
    """Many short falling tones at random moments."""
    live, chance, i = [], per_second/rate, 0
    while True:
        if noise() < chance:
            live.append([0.0, math.tau*rng.uniform(*pitches)/rate, rng.uniform(0.2,1)])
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
    turn = [1+0.12*math.sin(math.tau*24*i/rate) for i in range(rate//24*24)]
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
        beat.append(sum(g*math.sin(math.tau*(p*u - 18*u*u))*math.exp(-u*16)*min(1,u*120) for s,p,g in ((0.05,58,1),(0.36,70,0.7)) if (u := t-s) > 0))
    for i,a in enumerate(dull(rate,160)): yield beat[i % rate] + a*0.35
def drone(rate):
    # Every pitch completes whole cycles in the loop, and each fades on its own.
    voices = [(round(p*length)/length,g,swell(c,0.5,x)) for p,g,c,x in ((82.4,1,1,0),(123.5,0.7,2,0.2),(164.8,0.5,1,0.5),(165.4,0.35,3,0.7),(247.2,0.16,2,0.6))]
    size = 1024
    sine = [math.sin(math.tau*i/size) for i in range(size)]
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
            if u < 0.36: v += g*math.sin(math.tau*pitch*t)*max(0,math.sin(math.tau*u/0.045))**2*math.sin(math.pi*u/0.36)
        sing.append(v)
    for i,a in enumerate(dull(rate,500)): yield sing[i % len(sing)]*0.02 + a*0.45

bed("Noise", white, loudness=0.07)
bed("Pink", pink)
bed("Brown", brown, low, 0.12)
bed("Rain", rain)
bed("Roof", roof, low)
bed("Surf", surf, low, 0.1)
bed("Stream", stream)
bed("Breeze", breeze, low, 0.1)
bed("Fan", fan, low, 0.1)
bed("Cabin", cabin, low, 0.11)
bed("Fire", fire)
bed("Heartbeat", heart, low, 0.1)
bed("Drone", drone, low)
bed("Crickets", crickets, loudness=0.05)
