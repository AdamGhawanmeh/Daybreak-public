"""Full-screen landscapes behind a ringing alarm, 1080 x 2340. The clock sits in the upper middle, so that part stays calm."""
import random
from drawing import *
W, H = 540, 1170

def sky(sh, *stops): return rect(0, 0, W, H, 0, sh.lin(*stops))
def stars(seed, n, bottom, top=30):
    r = random.Random(seed)
    return "".join(circ(r.uniform(8, W-8), r.uniform(top, bottom), round(r.uniform(.7, 2.1), 2), "#fff", opacity=round(r.uniform(.35, .95), 2)) for _ in range(n))
def ridge(seed, y, height, detail, fill, sharp=False):
    """A mountain line built from random peaks, or soft hills."""
    r = random.Random(seed); n = detail; xs = [i*W/n for i in range(n+1)]
    ys = [y - r.random()*height*(1 if i % 2 else .25) for i in range(n+1)]
    d = f"M0 {H}L0 {ys[0]:.0f}"
    for i in range(n):
        if sharp:
            mx = (xs[i]+xs[i+1])/2; my = (ys[i]+ys[i+1])/2 + r.uniform(-1, 1)*height*.08
            d += f"L{mx:.0f} {my:.0f}L{xs[i+1]:.0f} {ys[i+1]:.0f}"
        else: mx = (xs[i]+xs[i+1])/2; d += f"C{mx:.0f} {ys[i]:.0f} {mx:.0f} {ys[i+1]:.0f} {xs[i+1]:.0f} {ys[i+1]:.0f}"
    return path(d+f"L{W} {H}Z", fill)
def glow(sh, x, y, r, c, a=.8): return circ(x, y, r, sh.rad((0, c, a), (.4, c, a*.45), (1, c, 0)))
def fir(x, y, h, fill):
    w = h*.42; d = f"M{x} {y-h}"
    for k, wide in ((.36, .5), (.66, .78), (1, 1)): d += f"L{x+w*wide/2:.1f} {y-h+h*k:.1f}L{x+w*wide*.24:.1f} {y-h+h*k:.1f}"
    back = "".join(f"L{x-w*wide*.24:.1f} {y-h+h*k:.1f}L{x-w*wide/2:.1f} {y-h+h*k:.1f}L{x-w*prev*.24:.1f} {y-h+h*up:.1f}" for (k, wide), (up, prev) in zip(((1, 1), (.66, .78), (.36, .5)), ((.66, .78), (.36, .5), (0, 0))))
    return path(d+back+"Z", fill)
def forest(seed, y, n, tall, fill, wobble=16):
    r = random.Random(seed)
    return "".join(fir(i*W/n + r.uniform(-9, 9), y + r.uniform(-wobble, wobble), tall*r.uniform(.6, 1.1), fill) for i in range(n+1)) + rect(0, y-wobble-2, W, H-y+wobble+2, 0, fill)
def mist(sh, y, h, c="#fff", a=.4): return rect(0, y, W, h, 0, sh.lin((0, c, 0), (.5, c, a), (1, c, 0)))
def bird(x, y, s=1, c="#3A2450"): return at(x, y, pen("M-15 0Q-8 -9 0 0Q8 -9 15 0", c, 3), s=s)
def softcloud(x, y, s, c, a): return at(x, y, *(ell(dx, dy, w, h, c) for dx, dy, w, h in ((0, 0, 90, 12), (-34, -11, 42, 14), (22, -15, 50, 18), (58, -3, 46, 11))), s=s).replace("<g ", f'<g opacity="{a}" ', 1)

def make(draw):
    def run(): sh = Sheet(W, H); sh.add(*draw(sh)); return sh
    return run
def hills(sh):
    return (sky(sh, "#2B2A5E", "#6E4590", "#DB5F80", "#FF9668", "#FFD48E"), stars(1, 60, 330), glow(sh, 340, 700, 330, "#FFE3A0"), circ(340, 700, 62, "#FFF1C2"), softcloud(120, 470, 1.1, "#FFB79A", .5), softcloud(430, 390, .9, "#F08FA0", .45),
        ridge(3, 800, 120, 6, "#C4618C"), mist(sh, 740, 130, "#FFD9B0", .5), ridge(5, 872, 100, 5, "#8D4A86"), mist(sh, 830, 110, "#FFC2A8", .32), ridge(8, 960, 90, 4, "#583673"), forest(4, 1062, 15, 96, "#36265C", 10), forest(9, 1140, 9, 150, "#211A42", 12), bird(150, 590), bird(190, 566, .7), bird(212, 604, .55))
def lake(sh):
    top = 760
    peaks = ridge(21, top, 210, 7, sh.lin("#8E7FC4", "#D693A8"), True) + ridge(34, top, 120, 8, sh.lin("#5A548F", "#8E6A9C"), True) + forest(2, top-2, 26, 50, "#2F3560", 3).split('<rect')[0]
    return (sky(sh, (0, "#3E5FA8"), (.35, "#8FA6DC"), (.55, "#FFC9A8"), (.66, "#FFE7B8"), (1, "#FFE7B8")), glow(sh, 170, 690, 280, "#FFF0B8"), circ(170, 676, 44, "#FFF8DC"), softcloud(390, 330, 1.2, "#fff", .5), softcloud(110, 250, .8, "#fff", .4), peaks,
        rect(0, top, W, H-top, 0, sh.lin("#F4B9A0", "#7F86BC", "#2F3F78")), f'<g clip-path="{sh.clip(rect(0, top, W, H-top, 0, "#000"))}"><g opacity=".42" transform="translate(0 {2*top}) scale(1 -1)">{peaks}</g></g>', path(f"M150 {top}H190L230 {H}H100Z", "#FFF0B8", opacity=.28), "".join(rect(x, y, w, 3, 1.5, "#fff", opacity=o) for x, y, w, o in ((60, 810, 130, .5), (250, 842, 90, .35), (130, 880, 190, .4), (330, 920, 140, .3), (40, 966, 180, .3))),
        forest(6, 1150, 7, 190, "#1B2450", 14))
def ocean(sh):
    y = 730
    glint = "".join(rect(270-w/2+dx, y+14+i*i*1.7+i*7, w, 5+i*.5, 3, "#FFE9B0", opacity=round(.9-i*.055, 2)) for i, (w, dx) in enumerate(((150, 0), (110, 12), (140, -10), (90, 8), (130, -14), (80, 18), (120, -6), (70, 14), (110, -18), (60, 6), (90, 12), (50, -10))))
    return (sky(sh, (0, "#2A2B66"), (.3, "#8E4C93"), (.52, "#F4707A"), (.63, "#FFC27E"), (1, "#FFC27E")), stars(7, 46, 260), glow(sh, 270, y, 360, "#FFE9A8", .9), circ(270, y-14, 86, "#FFF3C8"), softcloud(110, 500, 1.2, "#FFB08E", .6), softcloud(440, 590, 1, "#FFC9A0", .6), softcloud(400, 400, .8, "#D9709A", .5),
        rect(0, y, W, H-y, 0, sh.lin("#F0808A", "#7E4A9A", "#2C2C6C")), glint, path(f"M0 1010Q70 990 140 1010T280 1010T420 1010T560 1010V{H}H0Z", "#25306E", opacity=.6), path(f"M0 1070Q80 1048 160 1070T320 1070T480 1070T640 1070V{H}H0Z", "#1B2358"), at(420, y+2, path("M-34 0H34L24 14H-24Z", "#2A1E4A"), path("M-2 -4V-70L30 -4Z", "#3A2A5E"), path("M-6 -4V-54L-26 -4Z", "#4B3A78")), bird(140, 620), bird(176, 600, .7))
def desert(sh):
    return (sky(sh, "#33488F", "#A06AA8", "#FF9A78", "#FFD79A"), stars(9, 34, 220), glow(sh, 390, 640, 300, "#FFF0B0"), circ(390, 640, 58, "#FFF6D0"), path(f"M60 760L70 640H140L156 700H176L190 760Z", "#B45C78"), path("M250 770L262 690H300L312 770Z", "#C46A7C"), path(f"M0 800Q150 730 300 780T{W} 750V{H}H0Z", sh.lin("#F6A070", "#D86C66")),
        path(f"M0 890Q180 780 330 860Q440 916 {W} 850V{H}H0Z", sh.lin("#E8805E", "#B04E62")), path(f"M330 860Q440 916 {W} 850V{H}H120Q360 1000 330 860Z", "#8E3E62", opacity=.55), path(f"M0 1000Q160 930 320 1010T{W} 1000V{H}H0Z", sh.lin("#8E3E62", "#4B2550")),
        at(110, 1010, *(pen(d, "#2E1A40", 19) for d in ("M0 50V-90", "M0 -20H-34V-56", "M0 -40H32V-80")), s=1), at(456, 1030, *(pen(d, "#2E1A40", 13) for d in ("M0 30V-54", "M0 -10H22V-36")), s=1))
def wood(sh):
    shafts = "".join(path(f"M{x} 380L{x+w} 380L{x+w*2.2-160} {H}H{x-190}Z", "#FFF6C9", opacity=.13) for x, w in ((300, 46), (390, 30), (450, 60)))
    return (sky(sh, "#3D7C93", "#93CDBE", "#FFEDB4"), glow(sh, 400, 420, 380, "#FFFBD8"), circ(400, 420, 46, "#FFFCE4"), forest(12, 700, 19, 190, "#8CC4AE"), mist(sh, 590, 190, "#FFFBE0", .7), forest(14, 850, 13, 280, "#4D9483"), mist(sh, 760, 180, "#FFFBE0", .5), shafts, forest(18, 1010, 9, 390, "#266A66"), mist(sh, 940, 160, "#DFF7E0", .3), forest(23, 1150, 6, 420, "#124248"), bird(180, 470, 1, "#24595C"), bird(222, 446, .7, "#24595C"))
def city(sh):
    r = random.Random(41); out = []
    for y, tall, fill, n, lit in ((830, 260, "#A9668F", 11, 0), (930, 300, "#6B4482", 9, .22), (1060, 300, "#35285E", 7, .4)):
        x = -10
        while x < W:
            w = r.uniform(.7, 1.3)*W/n; h = tall*r.uniform(.4, 1); out.append(rect(round(x), round(y-h), round(w)+1, H, 3, fill))
            if r.random() < .35: out.append(rect(round(x+w/2), round(y-h-34), 3, 36, 1, fill))
            if lit:
                for wy in range(int(y-h+18), H-20, 26):
                    for wx in range(int(x+10), int(x+w-12), 19):
                        if r.random() < lit*.55: out.append(rect(wx, wy, 8, 12, 2, "#FFD98A", opacity=.85))
            x += w
    return (sky(sh, "#31306B", "#94508F", "#FF8A78", "#FFD08E"), stars(17, 40, 240), glow(sh, 230, 680, 330, "#FFE6A6"), circ(230, 660, 66, "#FFF2C8"), softcloud(420, 430, 1, "#FFAE98", .5), softcloud(110, 340, .8, "#D97A9C", .5), *out)
def snow(sh):
    house = path("M-46 0V-38L0 -72L46 -38V0Z", "#5A3550") + path("M-58 -34L0 -84L58 -34L46 -30L0 -70L-46 -30Z", "#fff") + rect(-30, -30, 22, 22, 3, "#FFD36E") + rect(8, -30, 18, 30, 3, "#8E4A5A") + rect(20, -92, 13, 30, 2, "#5A3550") + ell(34, -106, 12, 7, "#fff", opacity=.6) + ell(48, -122, 16, 8, "#fff", opacity=.4)
    return (sky(sh, "#33508F", "#8A8FD0", "#FFC0B0", "#FFE9CC"), glow(sh, 130, 640, 300, "#FFF3CE"), circ(130, 640, 46, "#FFFAE6"), ridge(51, 830, 260, 5, sh.lin("#FFFFFF", "#9FA9DA"), True), ridge(57, 860, 130, 7, sh.lin("#DCE4FA", "#7F8FC9"), True), path(f"M0 900Q150 840 300 890T{W} 870V{H}H0Z", "#E9EEFC"),
        forest(8, 936, 14, 90, "#4E6AA0", 8).split("<rect")[0], path(f"M0 960Q200 900 360 950T{W} 940V{H}H0Z", "#F6F8FF"), at(376, 966, house), fir(120, 1040, 170, "#2F4C80"), fir(66, 1062, 130, "#3B5C94"), fir(486, 1050, 150, "#2F4C80"), path(f"M0 1070Q180 1010 330 1056T{W} 1040V{H}H0Z", "#D5DEF6"), "".join(circ(random.Random(i).uniform(0, W), random.Random(i+99).uniform(100, H), random.Random(i+7).uniform(1.4, 3.6), "#fff", opacity=.8) for i in range(70)))
def night(sh):
    bands = "".join(path(f"M{x} 640Q{x+70} 470 {x-20} 330T{x+60} 60H{x+120}Q{x+30} 230 {x+100} 340T{x+90} 640Z", sh.lin((0, c, 0), (.45, c, a), (1, c, 0))) for x, c, a in ((60, "#5FF0B8", .5), (190, "#6FE0F0", .42), (320, "#B08BFF", .45)))
    return (sky(sh, "#0E1236", "#1B2658", "#37407E", "#5D5795"), stars(5, 150, 760), bands, at(410, 220, moon(sh, None, 34)), ridge(61, 850, 220, 6, "#39437F", True), ridge(66, 910, 120, 8, "#283168", True), forest(31, 1010, 20, 110, "#1A2150", 8), forest(37, 1120, 10, 200, "#0F1538", 12))
def blossom(sh):
    r = random.Random(73); bloom = ""
    for cx, cy, n, spread in ((430, 200, 120, 130), (520, 340, 90, 100), (330, 120, 70, 90), (250, 70, 40, 70)):
        for _ in range(n): bloom += circ(r.gauss(cx, spread*.45), r.gauss(cy, spread*.36), round(r.uniform(7, 17), 1), r.choice(("#FFC2D4", "#FF9DBB", "#FFDCE6", "#F784A8")), opacity=.92)
    petals = "".join(at(round(r.uniform(20, W-20)), round(r.uniform(320, 1100)), ell(0, 0, 8, 4.6, r.choice(("#FFC2D4", "#FFDCE6", "#FF9DBB"))), turn=round(r.uniform(0, 180))) for _ in range(34))
    return (sky(sh, "#7FA6E8", "#CBB6EE", "#FFCFC4", "#FFECC4"), glow(sh, 160, 640, 320, "#FFF7D4"), circ(160, 640, 54, "#FFFBE8"), ridge(81, 820, 130, 5, "#B7A3DC"), mist(sh, 740, 130, "#fff", .5), ridge(84, 910, 110, 4, "#8FBFAE"), ridge(87, 1010, 90, 4, "#5F9F92"), ridge(89, 1100, 70, 3, "#3C7A78"), pen("M560 520Q520 330 420 230Q360 170 240 90M470 290Q500 240 540 210M390 200Q400 140 420 90", "#6B4458", 15), bloom, petals)
scenes = {n: make(f) for n, f in dict(hills=hills, lake=lake, ocean=ocean, desert=desert, wood=wood, city=city, snow=snow, night=night, blossom=blossom).items()}
