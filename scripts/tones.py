"""Create short original, nonmusical alerts, loopable noise beds and the silent keep-alive track."""
import math, random, wave
from array import array
from pathlib import Path
dest = Path("App/Audio")
dest.mkdir(exist_ok=True)
rate = 22050
rng = random.Random(170)
for name in ("Pulse", "Beacon", "Noise", "Surf", "Breeze", "Silence"):
    samples = array("h")
    low = 0.0
    for i in range(8*rate):
        t=i/rate
        phase=t % (0.45 if name=="Pulse" else 1.1)
        if name in ("Surf","Breeze"):
            low = 0.92*low + 0.08*rng.uniform(-1,1)
            v = low*(0.44 + 0.28*math.sin(math.tau*t/8)) if name=="Surf" else low*0.5
        elif name=="Silence":
            v = 0
        elif name=="Noise":
            v = rng.uniform(-0.18,0.18)
        else:
            edge = max(0,min(1,phase*90,(0.26-phase)*40))
            v = 0.48 * edge * math.sin(math.tau*(860 if name=="Pulse" else 540)*t)
        samples.append(round(32767*v))
    with wave.open(str(dest/(name+".wav")),"wb") as out:
        out.setparams((1,2,rate,0,"NONE","not compressed"))
        out.writeframes(samples.tobytes())
