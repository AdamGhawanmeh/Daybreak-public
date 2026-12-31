"""Small helpers for writing SVG, and the objects that appear in several pictures. Objects are centred on 0,0."""
import math
tau = math.tau

class Sheet:
    def __init__(self, w, h): self.w, self.h, self.defs, self.body = w, h, [], []
    def _define(self, text):
        for i, known in enumerate(self.defs):
            if known == text: return f"url(#d{i})"
        self.defs.append(text); return f"url(#d{len(self.defs)-1})"
    def lin(self, *stops, angle=90):
        """A gradient over the painted shape. Stops are colours, or (position, colour[, opacity])."""
        a = math.radians(angle); x, y = math.cos(a)/2, math.sin(a)/2
        return self._define(f'<linearGradient id="ID" x1="{.5-x:.3f}" y1="{.5-y:.3f}" x2="{.5+x:.3f}" y2="{.5+y:.3f}">{self._stops(stops)}</linearGradient>')
    def rad(self, *stops, cx=.5, cy=.5, r=.5):
        return self._define(f'<radialGradient id="ID" cx="{cx}" cy="{cy}" r="{r}">{self._stops(stops)}</radialGradient>')
    def clip(self, shape): return self._define(f'<clipPath id="ID">{shape}</clipPath>')
    def _stops(self, stops):
        out = ""
        for i, s in enumerate(stops):
            at, color, alpha = (i/max(1, len(stops)-1), s, 1) if isinstance(s, str) else (*s, 1)[:3]
            out += f'<stop offset="{at:.3f}" stop-color="{color}" stop-opacity="{alpha}"/>'
        return out
    def add(self, *parts): self.body += parts; return self
    def svg(self):
        defs = "".join(d.replace('"ID"', f'"d{i}"') for i, d in enumerate(self.defs))
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {self.w} {self.h}"><defs>{defs}</defs>{"".join(self.body)}</svg>'

def attrs(o): return "".join(f' {k.replace("_","-")}="{v}"' for k, v in o.items())
def rect(x, y, w, h, r, fill, **o): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"{attrs(o)}/>'
def circ(x, y, r, fill, **o): return f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r}" fill="{fill}"{attrs(o)}/>'
def ell(x, y, a, b, fill, **o): return f'<ellipse cx="{x}" cy="{y}" rx="{a}" ry="{b}" fill="{fill}"{attrs(o)}/>'
def path(d, fill="none", **o): return f'<path d="{d}" fill="{fill}"{attrs(o)}/>'
def pen(d, color, width, **o): return path(d, stroke=color, stroke_width=width, stroke_linecap="round", stroke_linejoin="round", **o)
def at(x, y, *parts, s=1, turn=0): return f'<g transform="translate({x} {y}) rotate({turn}) scale({s})">{"".join(parts)}</g>'
def fade(alpha, *parts): return f'<g opacity="{alpha}">{"".join(parts)}</g>'
def star(x, y, r, color="#FFF3C4", **o):
    k = r*.28
    return path(f"M{x} {y-r}Q{x+k*.5} {y-k*.5} {x+r} {y}Q{x+k*.5} {y+k*.5} {x} {y+r}Q{x-k*.5} {y+k*.5} {x-r} {y}Q{x-k*.5} {y-k*.5} {x} {y-r}Z", color, **o)

INK = "#3A2450"
def face(mood, y=0, s=1):
    e, out = 17, []
    cheeks = circ(-29, 11, 7.5, "#FF6F61", opacity=.45) + circ(29, 11, 7.5, "#FF6F61", opacity=.45)
    def eyes(kind):
        if kind == "open": return "".join(ell(x, -4, 5.2, 7, INK) + circ(x+1.8, -7, 2, "#fff") for x in (-e, e))
        if kind == "closed": return "".join(pen(f"M{x-8} -3Q{x} 5 {x+8} -3", INK, 4) for x in (-e, e))
        if kind == "happy": return "".join(pen(f"M{x-8} 0Q{x} -10 {x+8} 0", INK, 4.2) for x in (-e, e))
        return "".join(ell(x, -1, 5.4, 6.4, INK) + rect(x-9, -11, 18, 9.5, 2, "#FFC36B") + pen(f"M{x-8} -1.5H{x+8}", INK, 3) for x in (-e, e)) # half open
    mouth = {
        "smile": pen("M-10 13Q0 23 10 13", INK, 4), "grin": path("M-15 11Q0 14 15 11Q13 30 0 30Q-13 30 -15 11Z", INK) + path("M-8 25Q0 19 8 25Q4 30 0 30Q-4 30 -8 25Z", "#FF6F61"),
        "flat": pen("M-7 17H7", INK, 4), "wave": pen("M-11 18Q-6 12 -1 17T10 16", INK, 4), "yawn": ell(0, 19, 7, 9, INK) + ell(0, 24, 4.5, 3.5, "#FF6F61"), "small": pen("M-6 15Q0 20 6 15", INK, 4)}
    kind, lips = {"happy": ("happy", "grin"), "calm": ("open", "smile"), "fair": ("open", "flat"), "sleepy": ("half", "yawn"), "groggy": ("half", "wave"), "asleep": ("closed", "small"), "proud": ("happy", "smile")}[mood]
    return at(0, y, cheeks, eyes(kind), mouth[lips], s=s)

def sun(sh, mood="calm", r=50, rays=12, ray=None):
    ray = ray or sh.lin("#FFD36E", "#FF8B4A")
    out = [circ(0, 0, r*1.75, sh.rad((0, "#FFD98A", .55), (.55, "#FFB765", .22), (1, "#FF9A62", 0)))]
    for i in range(rays):
        a = 360*i/rays; long = r*.42 if i % 2 == 0 else r*.27
        out.append(f'<g transform="rotate({a})">{rect(-r*.085, -r*1.24-long, r*.17, long, r*.085, "#FFB454")}</g>')
    out += [circ(0, 0, r, sh.lin("#FFE48F", "#FFAE56", "#FF8650")), path(f"M{-r*.72} {-r*.32}Q{-r*.5} {-r*.78} {-r*.02} {-r*.82}", stroke="#fff", stroke_width=r*.1, stroke_linecap="round", opacity=.45)]
    if mood: out.append(face(mood, 2, r/50))
    return "".join(out)

def moon(sh, mood="asleep", r=50, cap=False):
    out = [circ(0, 0, r*1.7, sh.rad((0, "#C9C4FF", .42), (1, "#8F87E8", 0))), circ(0, 0, r, sh.lin("#FFF6D9", "#F3D9A0")),
        circ(-r*.42, -r*.5, r*.13, "#E8C98C", opacity=.6), circ(r*.55, r*.42, r*.17, "#E8C98C", opacity=.55), circ(r*.2, -r*.66, r*.08, "#E8C98C", opacity=.5)]
    if mood: out.append(face(mood, 2, r/50))
    if cap:
        out.append(at(0, 0, path("M-44 -28Q-34 -84 18 -78Q66 -70 70 -22Q60 -40 38 -44L42 -26Q0 -48 -44 -28Z", sh.lin("#7C6CF0", "#5145B8")), pen("M-46 -27Q0 -50 44 -25", "#EDE9FF", 13), circ(70, -18, 9, "#EDE9FF"), s=r/50))
    return "".join(out)

def cloud(sh, a="#FFFFFF", b="#D7E3F7", s=1):
    return at(0, 0, path("M-52 26A24 24 0 0 1 -48 -21A34 34 0 0 1 14 -34A26 26 0 0 1 50 -12A21 21 0 0 1 48 26Z", sh.lin(a, b)), s=s)
def drop(sh, s=1, a="#8FDBFF", b="#2F93E8"):
    return at(0, 0, path("M0 -26C10 -8 19 1 19 12A19 19 0 0 1 -19 12C-19 1 -10 -8 0 -26Z", sh.lin(a, b)), pen("M-9 13A9 9 0 0 0 -2 21", "#fff", 4, opacity=.6), s=s)
def shadow(y=0, w=60, alpha=.22): return ell(0, y, w, w*.16, "#1C1233", opacity=alpha)

def phone(sh, screen="", w=78, h=140, a="#4B4470", b="#2A2347"):
    return (rect(-w/2, -h/2, w, h, 16, sh.lin(a, b)) + rect(-w/2+5, -h/2+5, w-10, h-10, 12, sh.lin("#6C5BD8", "#E8627A", "#FFB765"))
        + rect(-11, -h/2+9, 22, 6, 3, "#2A2347") + screen)
def camera(sh):
    return (shadow(56, 66) + rect(-28, -56, 56, 26, 9, "#C93A54") + rect(-66, -42, 132, 92, 20, sh.lin("#FF7A7F", "#E33A58")) + rect(-66, -12, 132, 32, 0, "#B92B48", opacity=.55)
        + circ(0, 4, 38, "#FFF3E4") + circ(0, 4, 30, sh.lin("#4B4470", "#221B3C")) + circ(0, 4, 19, sh.lin("#6FC9FF", "#5145B8")) + circ(-8, -5, 6.5, "#fff", opacity=.85) + circ(46, -27, 6.5, "#FFE08A") + rect(-54, -33, 22, 9, 4.5, "#FFC9B8"))
def mug(sh, a="#FF8E72", b="#E8475F", steam=True):
    out = shadow(48, 46) + pen("M34 -12A21 21 0 1 1 32 27", b, 12) + path("M-42 -28H36V22A24 24 0 0 1 12 46H-18A24 24 0 0 1 -42 22Z", sh.lin(a, b)) + ell(-3, -28, 39, 9, "#7B4630") + pen("M-31 -10V18", "#fff", 6, opacity=.35)
    if steam: out += "".join(pen(f"M{x} -46Q{x-8} -56 {x} -66T{x} -84", "#fff", 5, opacity=.55) for x in (-18, 0, 18))
    return out
def glass(sh):
    return (shadow(60, 40) + path("M-36 -56H36L28 56Q28 60 22 60H-22Q-28 60 -28 56Z", "#DFF3FF", opacity=.55) + path("M-33 -22Q-16 -32 0 -22T33 -22L27 52Q27 56 22 56H-22Q-27 56 -27 52Z", sh.lin("#8FDBFF", "#2F93E8"))
        + pen("M-22 -44L-17 38", "#fff", 5, opacity=.7) + circ(10, 8, 4.5, "#fff", opacity=.6) + circ(-3, 28, 3.2, "#fff", opacity=.6) + circ(14, 34, 2.6, "#fff", opacity=.6))
def book(sh):
    return (shadow(46, 70) + path("M0 -34Q-34 -52 -72 -38V38Q-34 26 0 44Q34 26 72 38V-38Q34 -52 0 -34Z", "#5145B8") + path("M0 -40Q-34 -56 -66 -43V30Q-34 20 0 37Z", sh.lin("#FFFDF4", "#EFE2CC", angle=0)) + path("M0 -40Q34 -56 66 -43V30Q34 20 0 37Z", sh.lin("#EFE2CC", "#FFFDF4", angle=0))
        + "".join(pen(f"M-55 {y}Q-34 {y-7} -13 {y+4}M55 {y}Q34 {y-7} 13 {y+4}", "#B9A6C9", 4) for y in (-26, -11, 4)) + path("M24 -50V-14L32 -22L40 -14V-51Q32 -53 24 -50Z", "#FC314C"))
def shoe(sh, a="#FF7A7F", b="#E33A58"):
    return (path("M-58 -26Q-44 -16 -26 -32L-14 -42Q10 -14 46 -6Q66 0 66 20V26H-62Q-68 0 -58 -26Z", sh.lin(a, b)) + rect(-66, 22, 134, 16, 8, "#FFF3E4") + pen("M-6 -28L-16 -17M7 -18L-4 -7M21 -10L11 2", "#fff", 5) + path("M-62 14Q-20 24 20 6L36 24H-62Z", "#fff", opacity=.25))

def person(sh, joints, shirt=("#FF7A7F", "#E33A58"), legs="#4B4470", skin="#F2B48C", hair="#3A2450", w=15):
    """A figure of rounded lines. Joints: head, neck, hip, elbow/hand and knee/foot of both sides."""
    j = joints; p = lambda *n: "M" + "L".join(f"{j[k][0]} {j[k][1]}" for k in n)
    def limb(n, c, wide): return pen(p(*n), c, wide)
    out = limb(("neck", "elbow2", "hand2"), skin, w*.72) + limb(("hip", "knee2", "foot2"), "#372F5C", w*.95)
    out += limb(("hip", "knee1", "foot1"), legs, w*.95) + pen(p("neck", "hip"), shirt[1], w*1.7) + pen(p("neck", "hip"), shirt[0], w*1.3)
    out += limb(("neck", "elbow1", "hand1"), skin, w*.72)
    for f in ("foot1", "foot2"): out += pen(f"M{j[f][0]} {j[f][1]}h{j.get('toe', 9)}", "#FFF3E4", w*.85)
    hx, hy = j["head"]
    return out + circ(hx, hy, 15, skin) + path(f"M{hx-15.5} {hy+1}A15.5 15.5 0 0 1 {hx+15} {hy-4}Q{hx+3} {hy-3} {hx-3} {hy-8}Q{hx-7} {hy} {hx-15.5} {hy+1}Z", hair)
