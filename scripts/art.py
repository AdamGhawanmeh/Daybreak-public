"""Draws every picture in Daybreak: SVG sources in Art/, rendered into the asset catalogs.
Usage: python3 scripts/art.py [sheet.png]   Needs rsvg-convert and Pillow. The results are committed, so building the app does not run it."""
import io, json, math, random, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from PIL import Image, ImageChops
from drawing import *
from scenes import scenes

W, H = 360, 260
GROUNDS = {
    "warm": (("#FF9E7A", "#FFD79A"), "#FFF0C2", "#F2765F", "#D9526B"),
    "move": (("#57B8C9", "#C9F0D2"), "#FFF6C9", "#3FA08E", "#2B7F83"),
    "mind": (("#6D7BEA", "#C7B8FA"), "#FFE9C4", "#5A5BC9", "#4343A3"),
}
def tile(ground, *draw):
    """A small landscape with the thing to do in front."""
    def make():
        sh = Sheet(W, H); (top, low), disc, far, near = GROUNDS[ground]
        sh.add(rect(0, 0, W, H, 0, sh.lin(top, low)), circ(268, 74, 84, sh.rad((0, disc, .75), (1, disc, 0))), circ(268, 74, 30, disc),
               at(66, 54, cloud(sh, "#FFFFFF", "#FFFFFF", .5) , s=1).replace("<g ", '<g opacity=".5" ', 1),
               path(f"M0 182Q70 132 150 168T{W} 150V{H}H0Z", far, opacity=.75), path(f"M0 214Q100 172 208 206T{W} 196V{H}H0Z", near))
        for d in draw: sh.add(d(sh))
        return sh
    return make

def label(text, x, y, size, color="#fff", **o):
    return f'<text x="{x}" y="{y}" font-family="Nunito, Quicksand, Comfortaa, DejaVu Sans" font-weight="800" font-size="{size}" text-anchor="middle" fill="{color}"{attrs(o)}>{text}</text>'

# --- Missions ---
def hunt(sh):
    lens = circ(0, 0, 56, "#FFFFFF", opacity=.28) + circ(0, 0, 56, "none", stroke="#FFF3E4", stroke_width=13)
    return at(168, 128, at(-2, 8, mug(sh, steam=False), s=.78), at(0, 0, pen("M44 44L84 82", "#7A3550", 20), pen("M44 44L84 82", "#A84A63", 11), lens, pen("M-36 -20A42 42 0 0 1 -14 -38", "#fff", 7, opacity=.8)), star(92, -54, 14), star(-84, -36, 10))
def beat(sh):
    bars = "".join(rect(x, 14-h/2, 10, h, 5, c) for x, h, c in ((-134, 26, "#FFF3E4"), (-114, 58, "#FFE08A"), (-94, 38, "#FFF3E4"), (84, 38, "#FFF3E4"), (104, 66, "#FFE08A"), (124, 30, "#FFF3E4")))
    mic = shadow(98, 46) + rect(-30, -84, 60, 108, 30, sh.lin("#7C6CF0", "#4A3DB0")) + "".join(pen(f"M-16 {y}H16", "#fff", 5, opacity=.45) for y in (-56, -40, -24)) + pen("M-46 -8V4A46 46 0 0 0 46 4V-8", "#FFF3E4", 10) + pen("M0 52V88M-28 92H28", "#FFF3E4", 10)
    return at(180, 118, bars, mic)
def steps(sh):
    body = dict(head=(8, -74), neck=(2, -50), hip=(-4, -4), elbow1=(24, -30), hand1=(42, -44), elbow2=(-24, -30), hand2=(-34, -8), knee1=(22, 20), foot1=(20, 56), knee2=(-16, 26), foot2=(-44, 44))
    prints = "".join(at(x, y, ell(0, 0, 11, 6, "#fff"), ell(15, -1, 5, 5, "#fff"), turn=-12) for x, y in ((-116, 84), (-78, 72)))
    return at(196, 140, fade(.55, prints), shadow(66, 56), person(sh, body))
def barcode(sh):
    code = "".join(rect(x, -26, w, 52, 1, INK) for x, w in ((-44, 6), (-34, 3), (-27, 8), (-14, 3), (-7, 5), (3, 9), (16, 3), (23, 6), (34, 3), (40, 5)))
    corners = "".join(pen(f"M{sx*84} {sy*34}V{sy*58}H{sx*58}", "#fff", 9) for sx in (-1, 1) for sy in (-1, 1))
    return at(180, 128, shadow(80, 70), rect(-62, -44, 124, 88, 14, sh.lin("#FFFFFF", "#F1E7DA")), code, corners, rect(-84, -3.5, 168, 7, 3.5, "#FC314C"), rect(-84, -14, 168, 28, 14, "#FC314C", opacity=.22))
def shake(sh):
    ring = "".join(pen(f"M{s*62} -46A78 78 0 0 1 {s*62} 46", "#fff", 9, opacity=.9) + pen(f"M{s*86} -62A106 106 0 0 1 {s*86} 62", "#fff", 8, opacity=.5) for s in (1, -1))
    return at(180, 126, shadow(98, 52), ring, at(0, 0, phone(sh, at(0, 4, sun(sh, "happy", 17, 10)), 88, 152), turn=11))
def photo(sh): return at(180, 128, camera(sh), pen("M-86 -52V-74H-62M86 -52V-74H62M-86 60V80H-62M86 60V80H62", "#fff", 7, opacity=.85), star(74, -92, 13), s=1.02)
def squat(sh):
    body = dict(head=(8, -62), neck=(4, -38), hip=(-26, 14), elbow1=(30, -34), hand1=(58, -36), elbow2=(28, -28), hand2=(54, -28), knee1=(20, 14), foot1=(4, 58), knee2=(12, 20), foot2=(-6, 58), toe=14)
    arrows = "".join(pen(d, "#fff", 9) for d in ("M96 -40V32M80 16L96 34L112 16",))
    return at(170, 138, shadow(68, 60), arrows, person(sh, body, ("#FFB765", "#F0883E"), w=17))
def memory(sh):
    lit = {(0, 1), (1, 2), (2, 0), (1, 0)}; out = ""
    for r in range(3):
        for c in range(3):
            on = (r, c) in lit; x, y = c*54-80, r*54-80
            out += rect(x, y+5, 48, 48, 13, "#2A2A73", opacity=.35) + rect(x, y, 48, 48, 13, sh.lin("#FFE48F", "#FF9A54") if on else sh.lin("#8E95F5", "#6E70DD"))
            if on: out += star(x+24, y+24, 13, "#fff")
    return at(180, 132, out)
def typing(sh):
    keys = ""
    for r, (n, off) in enumerate(((7, 0), (6, 11), (5, 22))):
        for c in range(n): keys += rect(-80+off+c*23, -16+r*24, 19, 19, 5, "#FFFFFF" if (r, c) != (1, 3) else "#FC314C")
    note = rect(-70, -92, 140, 54, 16, "#fff") + path("M-14 -40L0 -22L14 -40Z", "#fff") + pen("M-50 -74H18M-50 -56H-6", "#8B7BD8", 8) + rect(4, -64, 5, 16, 2, "#FC314C")
    return at(180, 150, shadow(86, 100), rect(-98, -32, 196, 112, 20, sh.lin("#4B4470", "#2E2758")), keys, rect(-46, 57, 92, 14, 7, "#fff", opacity=.85), note)
def blocks(sh, items):
    out = ""
    for x, y, text, a, b, turn in items: out += at(x, y, rect(-33, -28, 66, 66, 17, "#1D1A52", opacity=.28), rect(-33, -33, 66, 66, 17, sh.lin(a, b)), rect(-26, -28, 52, 12, 6, "#fff", opacity=.25), glyph(text), turn=turn)
    return out
def glyph(t):
    """Signs drawn as lines, so no font is needed."""
    lines = {"+": "M-14 0H14M0 -14V14", "-": "M-14 0H14", "x": "M-11 -11L11 11M11 -11L-11 11", "=": "M-13 -7H13M-13 8H13", "?": "M-9 -9A10 10 0 1 1 3 1Q0 3 0 8M0 17V17.5",
        "7": "M-10 -15H10L-3 16", "3": "M-9 -12Q0 -20 8 -12Q12 -3 0 -1Q14 1 9 11Q1 20 -10 12", "2": "M-9 -9Q-6 -18 3 -16Q13 -12 7 -2L-10 15H11", "5": "M9 -15H-7L-9 -2Q6 -8 10 4Q9 17 -10 14", "4": "M4 16V-16L-11 6H11", "8": "M0 -1A8 8 0 1 1 .1 -1A9 9 0 1 1 0 -1"}
    return pen(lines[t], "#fff", 7.5)
def maths(sh): return at(180, 130, shadow(84, 96), blocks(sh, ((-72, 30, "7", "#FF9A8A", "#E8475F", -7), (0, 24, "+", "#FFD36E", "#F79A3C", 4), (72, 30, "5", "#7FE0C6", "#2FA892", 8), (-34, -46, "3", "#8FCBFF", "#3E86E8", 5), (38, -48, "x", "#C9A6FF", "#8A5BE0", -6))))
def symbol(sh):
    hole = at(-2, 0, rect(-33, -33, 66, 66, 17, "#fff", opacity=.22), rect(-33, -33, 66, 66, 17, "none", stroke="#fff", stroke_width=5, stroke_dasharray="11 9"), glyph("?"))
    return at(180, 128, blocks(sh, ((-78, 0, "8", "#8FCBFF", "#3E86E8", 0), (74, 0, "2", "#8FCBFF", "#3E86E8", 0))), hole, at(-30, 78, blocks(sh, ((0, 0, "+", "#FFD36E", "#F79A3C", -8), (62, 4, "-", "#FF9A8A", "#E8475F", 7))), s=.72))
def tapping(sh):
    hand = path("M-10 -46A10 10 0 0 1 10 -46V-6L36 0Q50 4 48 18L42 54Q40 66 28 66H-8Q-18 66 -24 58L-46 24Q-50 14 -40 10Q-32 8 -26 16L-10 32Z", "#F2B48C") + pen("M10 -6V14M26 -3V16", "#D98F68", 4) + rect(-14, 62, 48, 20, 8, "#FC314C")
    return at(180, 116, at(-74, 34, sun(sh, "happy", 18, 10)), at(82, -48, sun(sh, "happy", 15, 10)), at(-8, -26, sun(sh, "proud", 32, 12)), pen("M-52 -62L-62 -72M36 -62L46 -72M-8 -80V-92", "#fff", 7), at(8, 36, hand))
def pairs(sh):
    def card(x, y, turn, front): return at(x, y, rect(-34, -44, 68, 94, 14, "#1D1A52", opacity=.25), rect(-34, -48, 68, 94, 14, "#FFFDF4" if front else sh.lin("#FF9A8A", "#E8475F")), front or star(0, 0, 18, "#fff", opacity=.7), turn=turn)
    return at(180, 130, card(-104, 6, -9, ""), card(104, 6, 9, ""), card(-36, -4, -3, at(0, 0, sun(sh, "happy", 15, 10))), card(36, -4, 4, at(0, 0, sun(sh, "happy", 15, 10))))
def puzzle(sh):
    out = ""; piece = 52
    pic = lambda: rect(-78, -78, 156, 156, 0, sh.lin("#5B3F7D", "#E8627A", "#FFB765")) + circ(8, 14, 30, "#FFE9A8") + path("M-78 40Q-30 6 20 36T78 26V78H-78Z", "#4B3A78") + path("M-78 60Q-20 34 78 58V78H-78Z", "#2E2758")
    for r in range(3):
        for c in range(3):
            x, y = c*piece-78, r*piece-78; dx, dy, t = (34, -22, 13) if (r, c) == (0, 2) else (0, 0, 0)
            if (r, c) == (0, 2): out += rect(x+2, y+2, 48, 48, 9, "#fff", opacity=.25)
            clip = sh.clip(rect(x+2, y+2, 48, 48, 9, "#000"))
            out += f'<g transform="translate({dx} {dy}) rotate({t} {x+26} {y+26})"><g clip-path="{clip}">{pic()}</g></g>'
    return at(172, 132, out)
def colours(sh):
    def drip(x, y, c, turn): return at(x, y, circ(0, 0, 25, c), circ(-8, -9, 6, "#fff", opacity=.5), turn=turn)
    pal = path("M-92 6C-92 -52 -38 -78 14 -74C70 -70 100 -36 96 2C93 30 66 28 50 30C30 33 40 54 24 66C-6 84 -92 60 -92 6Z", sh.lin("#FFF3E4", "#E9CFB4"))
    return at(180, 128, at(0, 8, path("M-92 6C-92 -52 -38 -78 14 -74C70 -70 100 -36 96 2C93 30 66 28 50 30C30 33 40 54 24 66C-6 84 -92 60 -92 6Z", "#1D1A52", opacity=.25)), pal, *(circ(x, y, 17, c) + circ(x-5, y-6, 4, "#fff", opacity=.55) for x, y, c in ((-52, -10, "#FC314C"), (-26, -44, "#FFC23C"), (18, -48, "#2FA892"), (60, -26, "#3E86E8"), (-46, 30, "#8A5BE0"))), circ(4, 34, 10, "#5A5BC9"))
def none(sh): return at(180, 128, sun(sh, "calm", 46))
missions = {"hunt": ("warm", hunt), "beat": ("warm", beat), "steps": ("move", steps), "barcode": ("move", barcode), "shake": ("move", shake), "photo": ("move", photo), "squat": ("move", squat),
    "memory": ("mind", memory), "typing": ("mind", typing), "math": ("mind", maths), "symbol": ("mind", symbol), "tapping": ("move", tapping), "pairs": ("mind", pairs), "puzzle": ("mind", puzzle), "colours": ("mind", colours)}

# --- Small drawings on a clear ground, 200 x 200 ---
def spot(draw, size=200):
    def make(): sh = Sheet(size, size); sh.add(at(size/2, size/2, draw(sh))); return sh
    return make
def Z(x, y, s, c="#C9C4FF"): return pen(f"M{x} {y}h{s}l{-s} {s*1.1}h{s}", c, s*.32)
def peeking(sh, mood, *front): return at(0, -6, sun(sh, mood, 44)) + "".join(front)
def foggy(sh): return at(0, -8, sun(sh, "groggy", 42), s=1) + "".join(rect(x, y, w, 15, 7.5, "#DCE4F5", opacity=.93) for x, y, w in ((-78, 18, 122), (-46, 38, 122), (-82, 58, 104)))
def drowsy(sh): return at(-4, 8, moon(sh, "asleep", 50, cap=True)) + Z(62, -72, 15) + Z(46, -50, 10)
def fair(sh): return at(14, -14, sun(sh, "fair", 42)) + at(-22, 42, cloud(sh, s=1.05))
def clear(sh): return at(0, -4, sun(sh, "calm", 48))
def bright(sh): return at(0, 0, sun(sh, "happy", 52)) + star(-76, -62, 12, "#FFC23C") + star(78, -54, 15, "#FFC23C") + star(72, 66, 10, "#FFC23C")

def pills(sh): return shadow(58, 60) + at(-22, 4, rect(-32, -40, 64, 92, 14, sh.lin("#FFA36B", "#E8623E")), rect(-36, -58, 72, 24, 8, "#FFF3E4"), rect(-32, -10, 64, 38, 0, "#FFF3E4"), pen("M0 -2V20M-11 9H11", "#FC314C", 7)) + at(46, 34, rect(-17, -30, 34, 60, 17, "#FFF3E4"), path("M-17 0V-13A17 17 0 0 1 17 -13V0Z", "#3E86E8"), turn=52)
def stretch(sh):
    body = dict(head=(18, -50), neck=(4, -30), hip=(-14, 22), elbow1=(24, -62), hand1=(46, -82), elbow2=(-18, -52), hand2=(6, -82), knee1=(16, 34), foot1=(44, 58), knee2=(-34, 40), foot2=(-60, 58))
    return shadow(70, 74) + at(0, 64, rect(-80, -4, 160, 13, 6.5, "#8A5BE0")) + person(sh, body, ("#7FE0C6", "#2FA892"))
def calm_minute(sh):
    legs = pen("M-6 32Q-56 30 -44 50H30M6 32Q56 30 44 50H-20", "#4B4470", 18)
    top = pen("M0 -20V28", "#8A5BE0", 27) + pen("M0 -20V28", "#A77BF2", 20) + pen("M-6 -18Q-40 0 -42 36M6 -18Q40 0 42 36", "#F2B48C", 11)
    return circ(0, -4, 78, sh.rad((0, "#FFD98A", .6), (1, "#FF9A62", 0))) + shadow(64, 66) + legs + top + circ(0, -46, 17, "#F2B48C") + path("M-17 -48A17 17 0 0 1 17 -48Q0 -56 -17 -48Z", INK) + circ(0, -68, 8, INK) + pen("M-9 -45q3 3 6 0M3 -45q3 3 6 0", INK, 2.6)
def early(sh):
    return f'<g clip-path="{sh.clip(rect(-80, -90, 160, 132, 0, "#000"))}">{at(0, 34, sun(sh, "calm", 46))}</g>' + rect(-84, 38, 168, 13, 6.5, "#FC314C") + rect(-52, 60, 104, 10, 5, "#FF9A8A") + rect(-24, 78, 48, 8, 4, "#FFC9B8")
def spark(sh): return star(-8, 8, 62, sh.lin("#FFE48F", "#FF8650")) + star(54, -50, 24, "#FF8B4A") + star(58, 52, 16, "#FFC23C")

def shower(sh): return pen("M-56 72V-40Q-56 -72 -22 -72Q8 -72 8 -48", "#9AA4C8", 11) + path("M-26 -28A34 34 0 0 1 42 -28Z", sh.lin("#C6D0EE", "#8C97C2")) + "".join(rect(x, y, 7, 20, 3.5, "#4FB3F2") for x, y in ((-20, -14), (4, -14), (28, -14), (-9, 14), (16, 14), (-20, 42), (4, 42), (28, 42))) + ell(8, 76, 48, 8, "#8FDBFF", opacity=.7)
def brush(sh): return at(0, 0, rect(-84, -9, 168, 19, 9.5, sh.lin("#7FE0C6", "#2FA892")), rect(30, -34, 48, 27, 7, "#FFFFFF"), "".join(rect(33+i*9, -34, 5, 25, 2, "#BFE6FF") for i in range(5)), path("M26 -36Q34 -54 50 -46Q66 -58 82 -38Q74 -30 54 -32Q38 -28 26 -36Z", sh.lin("#FF9A8A", "#FC314C")), turn=-32) + star(-58, -48, 13, "#8FDBFF") + star(60, 58, 11, "#8FDBFF")
def bed(sh): return shadow(62, 84) + rect(-86, -34, 16, 90, 8, "#8A5A44") + rect(-78, 14, 162, 30, 10, "#A86E52") + rect(-78, -2, 160, 26, 10, "#FFF3E4") + rect(-70, -22, 46, 28, 13, "#FFFFFF") + path("M-20 -8Q30 -24 82 -8V30H-20Z", sh.lin("#8E95F5", "#5A5BC9")) + pen("M-14 0Q30 -12 78 0", "#fff", 5, opacity=.4) + rect(70, 4, 14, 52, 7, "#8A5A44") + star(24, -50, 14) + star(52, -66, 9)
def breakfast(sh): return shadow(48, 80) + ell(0, 30, 80, 22, "#FFFFFF") + ell(0, 26, 62, 14, "#E4E9F8") + path("M-46 22Q-60 -4 -36 -8Q-30 -30 -4 -20Q22 -32 26 -6Q46 2 34 20Q-4 34 -46 22Z", "#FFFDF4") + circ(-6, 2, 16, sh.lin("#FFD36E", "#FF9A3C")) + circ(-11, -3, 4.5, "#fff", opacity=.7) + at(46, -12, rect(-8, -30, 16, 52, 5, "#C97B4A"), rect(-24, -38, 48, 34, 14, "#D98F5C"), rect(-17, -32, 34, 24, 9, "#F4C78C"), turn=12)
def coffee(sh): return at(0, 14, mug(sh))
def clothes(sh): return shadow(76, 52) + path("M-28 -62L-74 -36L-58 0L-40 -8V68H40V-8L58 0L74 -36L28 -62Q0 -42 -28 -62Z", sh.lin("#8FCBFF", "#3E86E8")) + pen("M-28 -62Q0 -40 28 -62", "#2B66C4", 8) + star(0, 14, 18, "#FFE08A")
def walk(sh): return shadow(52, 74, .16) + at(-14, 22, shoe(sh, "#8FCBFF", "#3E86E8"), s=.92) + at(18, -28, shoe(sh, "#8FCBFF", "#3E86E8"), s=.78, turn=-14)
def journal(sh): return shadow(74, 56) + rect(-54, -70, 104, 142, 14, sh.lin("#FF9A8A", "#E8475F")) + rect(-40, -58, 84, 118, 8, "#FFFDF4") + "".join(pen(f"M-28 {y}H{x}", "#C9B6D6", 6) for y, x in ((-36, 30), (-16, 24), (4, 30), (24, 6))) + "".join(circ(-54, y, 5, "#FFF3E4") for y in (-46, -16, 14, 44)) + at(48, 20, rect(-8, -56, 16, 78, 3, "#FFC23C"), path("M-8 22H8L0 42Z", "#F4C78C"), path("M-3 34H3L0 42Z", INK), rect(-8, -64, 16, 14, 5, "#FC314C"), turn=28)
def window(sh): return rect(-70, -74, 140, 142, 12, "#FFF3E4") + f'<g clip-path="{sh.clip(rect(-58, -62, 116, 118, 6, "#000"))}">{rect(-58, -62, 116, 118, 0, sh.lin("#6FC1F0", "#FFE3B0"))}{at(16, 10, sun(sh, None, 20, 10))}{path("M-58 34Q-10 6 58 30V60H-58Z", "#3FA08E")}</g>' + pen("M0 -62V56M-58 -4H58", "#FFF3E4", 8) + path("M-74 -78Q-38 -70 -46 -20Q-54 30 -78 44Z", "#FC314C", opacity=.9) + path("M74 -78Q38 -70 46 -20Q54 30 78 44Z", "#FC314C", opacity=.9) + rect(-82, -84, 164, 13, 6.5, "#C93A54") + rect(-80, 64, 160, 13, 6.5, "#EAD3BE")
def tidy(sh): return shadow(70, 60) + at(-22, 0, rect(-6, -82, 12, 108, 6, "#C98A5A"), path("M-24 22H24L34 68H-34Z", sh.lin("#FFD36E", "#F79A3C")), pen("M-14 38L-18 62M0 38V62M14 38L18 62", "#D9772E", 4), rect(-26, 14, 52, 14, 5, "#FC314C"), turn=14) + star(50, -30, 17, "#FFC23C") + star(66, 12, 10, "#FFC23C") + star(34, 4, 8, "#FFC23C")
def music(sh): return pen("M-34 48V-42L48 -60V30", "#8A5BE0", 13) + ell(-52, 50, 24, 18, sh.lin("#A77BF2", "#6B45C4")) + ell(30, 32, 24, 18, sh.lin("#A77BF2", "#6B45C4")) + pen("M-34 -20L48 -38", "#8A5BE0", 12)

# Sleep and alarm sounds
def disc(sh, a, b, *parts): return circ(0, 0, 86, sh.lin(a, b)) + f'<g clip-path="{sh.clip(circ(0, 0, 86, "#000"))}">{"".join(parts)}</g>'
def surf(sh): return disc(sh, "#5B4FA8", "#F79A7A", circ(26, -22, 26, "#FFE9A8"), path("M-90 14Q-60 -4 -30 14T30 14T90 14V90H-90Z", "#3E86E8"), path("M-90 34Q-55 16 -20 34T50 34T120 34V90H-90Z", "#2B66C4"), path("M-90 56Q-60 42 -30 56T30 56T90 56V90H-90Z", "#1E4C9C"), pen("M-60 22q12 -9 24 0M12 42q12 -9 24 0", "#fff", 5, opacity=.8))
def rainy(sh): return disc(sh, "#46507E", "#7C8FC4", "".join(pen(f"M{x} {y}l-8 20", "#A9DCFF", 6) for x, y in ((-34, 24), (-6, 30), (22, 24), (48, 30), (-20, 52), (10, 56), (36, 52))), at(2, -16, cloud(sh, "#FFFFFF", "#C3CFEA", 1.02)))
def roof(sh): return disc(sh, "#3B4270", "#6D7BB4", "".join(pen(f"M{x} {y}l-7 17", "#A9DCFF", 5) for x, y in ((-60, -46), (-34, -62), (-6, -70), (22, -62), (52, -46), (66, -14), (-70, -10))), rect(-42, 10, 84, 80, 4, "#F4D9B8"), path("M-66 18L0 -36L66 18Z", sh.lin("#FF8E72", "#D9425A")), rect(-14, 34, 28, 26, 5, "#FFD36E"), pen("M0 34V60M-14 47H14", "#A86E52", 4))
def stream(sh): return disc(sh, "#8AD0B4", "#3F9C82", path("M-90 -20Q-30 -46 20 -24T90 -30V90H-90Z", "#2F7D68"), path("M-6 -30Q30 -8 -8 14Q-44 38 14 90H80Q36 40 44 12Q50 -12 14 -30Z", sh.lin("#BDEBFF", "#3E9BE8")), pen("M14 0q10 8 0 18M22 44q-2 14 10 26", "#fff", 5, opacity=.8), ell(-44, 44, 22, 13, "#8C97A8"), ell(-50, 40, 12, 6, "#B4BECF"), path("M-60 -22L-44 -64L-28 -22Z", "#226653"), path("M56 -20L70 -60L88 -20Z", "#226653"))
def breeze(sh): return disc(sh, "#7FC9D9", "#D2F1DF", pen("M-60 -18H20A17 17 0 1 0 4 -38", "#fff", 10), pen("M-46 8H48A18 18 0 1 1 30 28", "#fff", 10), pen("M-62 32H-10A13 13 0 1 1 -22 47", "#fff", 9), at(46, -44, path("M-13 0Q0 -17 17 -9Q12 11 -13 0Z", "#3FA08E"), turn=-10))
def fire(sh): return disc(sh, "#241C45", "#5B2F55", circ(0, 22, 62, sh.rad((0, "#FFB347", .8), (1, "#FF6A3C", 0))), path("M0 -54Q8 -26 28 -8Q42 10 30 34Q18 52 0 52Q-20 52 -31 34Q-40 12 -22 -6Q-20 8 -10 8Q-14 -26 0 -54Z", sh.lin("#FF9A3C", "#F0453E")), path("M2 -10Q8 6 16 16Q20 34 0 46Q-20 38 -14 18Q-8 22 -4 16Q-6 2 2 -10Z", "#FFE08A"), at(0, 56, rect(-46, -8, 92, 15, 7.5, "#8A5A44"), turn=12), at(0, 56, rect(-46, -8, 92, 15, 7.5, "#A86E52"), turn=-12))
def crickets(sh): return disc(sh, "#1E2B55", "#2F6B68", circ(38, -38, 17, "#FFF3C4"), star(-44, -48, 8), star(-8, -62, 6), "".join(pen(d, "#3FA57C", 7) for d in ("M-66 90Q-62 40 -40 22", "M-50 90Q-46 50 -58 34", "M66 90Q60 44 40 28", "M50 90Q50 50 64 34")), at(0, 34, pen("M-10 6L-24 -14L-34 14M8 6L22 14", "#5FBF6A", 5), ell(0, 0, 29, 11, sh.lin("#A6E07F", "#56A85B")), circ(25, -4, 9.5, "#8FD46F"), circ(28, -6, 2.8, INK), pen("M31 -11Q42 -28 54 -26M27 -12Q30 -30 40 -36", "#8FD46F", 3)))
def fan(sh): return disc(sh, "#8FB4DB", "#DDEBF9", rect(-6, 26, 12, 40, 3, "#7E8CB0"), rect(-30, 60, 60, 12, 6, "#5F6D94"), circ(0, -8, 50, "#FFFFFF", opacity=.55), "".join(f'<g transform="translate(0 -8) rotate({a})">{path("M0 0Q-22 -18 -8 -42Q14 -44 14 -20Q12 -6 0 0Z", sh.lin("#6FB7F5", "#3E7FD6"))}</g>' for a in (0, 120, 240)), circ(0, -8, 9, "#FC314C"), circ(0, -8, 50, "none", stroke="#6B7AA6", stroke_width=6), circ(0, -8, 32, "none", stroke="#6B7AA6", stroke_width=2, opacity=.6))
def cabin(sh): return disc(sh, "#4C4A86", "#E88A86", at(-30, 44, cloud(sh, "#fff", "#FFD9C9", .8)), at(52, 24, cloud(sh, "#fff", "#FFD9C9", .5)), at(0, -8, path("M-66 8Q-60 -8 -34 -8H44Q66 -6 72 6Q64 16 40 16H-44Q-60 16 -66 8Z", sh.lin("#FFFFFF", "#D3DBF0")), path("M-58 -4L-74 -34H-58L-36 -6Z", "#FC314C"), path("M-4 6L-32 42H-14L26 8Z", "#AEB9DA"), "".join(circ(x, 1, 3.4, "#4C6FC4") for x in (-20, -6, 8, 22, 36)), turn=-10))
def waves(sh, a, b, amps, c="#fff"): return disc(sh, a, b, "".join(rect(-62+i*13.6, -h/2, 7.6, h, 3.8, c, opacity=.95) for i, h in enumerate(amps)))
def heartbeat(sh): return disc(sh, "#FF9EAE", "#E8475F", path("M0 48Q-56 12 -50 -18Q-44 -46 -20 -42Q-6 -40 0 -24Q6 -40 20 -42Q44 -46 50 -18Q56 12 0 48Z", "#FFF3F0"), pen("M-46 4H-18L-9 -16L6 24L15 4H46", "#FC314C", 6))
def drone(sh): return disc(sh, "#3A2F78", "#9D6BD6", *(circ(0, 0, r, "none", stroke="#fff", stroke_width=5, opacity=o) for r, o in ((66, .2), (50, .35), (34, .6))), circ(0, 0, 18, sh.lin("#FFE48F", "#FF8650")))
def bell(sh): return disc(sh, "#FFC98A", "#F27A5E", at(0, 4, path("M-44 32Q-32 20 -32 -8A32 32 0 0 1 32 -8Q32 20 44 32Z", sh.lin("#FFF1B8", "#FFC23C")), rect(-50, 28, 100, 13, 6.5, "#F0A028"), circ(0, 48, 10, "#C9731E"), rect(-7, -52, 14, 15, 7, "#F0A028"), pen("M-18 -10Q-18 -22 -8 -26", "#fff", 5, opacity=.8)))
def birds(sh): return disc(sh, "#8AD6E8", "#FFF0C2", pen("M-90 50Q-20 34 90 48", "#8A5A44", 10), at(-6, 6, path("M-34 6Q-36 -30 0 -34Q30 -34 34 -6Q38 28 4 34Q-26 36 -34 6Z", sh.lin("#6FB7F5", "#3E7FD6")), path("M-20 14Q-14 34 12 32Q28 28 30 10Q4 26 -20 14Z", "#FFF3E4"), path("M-26 4Q-60 -4 -72 16Q-48 26 -20 20Z", "#2B66C4"), path("M32 -12L50 -6L32 2Z", "#FFB347"), circ(16, -14, 4.6, INK), circ(17.5, -15.6, 1.6, "#fff")), pen("M54 -46V-28M54 -46L70 -50V-32", "#FC314C", 5), circ(50, -27, 5.5, "#FC314C"), circ(66, -31, 5.5, "#FC314C"))
def beacon(sh): return disc(sh, "#4A2650", "#E8475F", *(path(d, "#FFE08A", opacity=.85) for d in ("M-22 -6L-90 -44V24Z", "M22 -6L90 -44V24Z")), rect(-34, 34, 68, 20, 8, "#FFF3E4"), path("M-26 36V-4A26 26 0 0 1 26 -4V36Z", sh.lin("#FF7A5F", "#FC314C")), pen("M-14 24V-2A12 12 0 0 1 -4 -14", "#fff", 6, opacity=.6))
def upbeat(sh): return disc(sh, "#FFB15E", "#F0628A", *(at(x, 6, rect(-9, -h, 18, 2*h, 6, c), circ(0, -h+9, 3, "#fff", opacity=.8), circ(0, h-9, 3, "#fff", opacity=.8)) for x, h, c in ((-48, 44, "#6B45C4"), (-24, 38, "#3E86E8"), (0, 32, "#2FA892"), (24, 26, "#FFD36E"), (48, 20, "#FFF3E4"))), pen("M-52 -62L-30 -30", "#8A5A44", 6), circ(-28, -27, 10, "#FC314C"))
def own(sh): return disc(sh, "#9AA0F2", "#5B52C4", rect(-20, -52, 40, 70, 20, "#FFF3E4"), pen("M-34 -6V0A34 34 0 0 0 34 0V-6M0 36V54M-20 56H20", "#FFF3E4", 8), circ(46, -44, 10, "#FC314C"))
def silent(sh): return disc(sh, "#39396B", "#6C68A8", at(-4, 2, moon(sh, "asleep", 34)), Z(38, -50, 13, "#fff"))

def thunder(sh): return disc(sh, "#2C2F5E", "#5A5F9C", at(0, -22, cloud(sh, "#AEB6DA", "#666DA3", 1.12)), path("M10 -4L-20 34H-3L-13 70L28 22H8L20 -4Z", sh.lin("#FFE48F", "#FFA63C")), "".join(pen(f"M{x} {y}l-7 18", "#A9DCFF", 5) for x, y in ((-46, 18), (-36, 48), (42, 24), (50, 50))))
def purr(sh): return disc(sh, "#FFCFA3", "#F08A6B", ell(0, 58, 74, 26, "#C95A5F"), path("M-56 48Q-62 6 -20 0Q34 -6 54 26Q64 56 30 60H-34Q-52 60 -56 48Z", sh.lin("#7A6BC4", "#54479E")), path("M50 30Q74 40 58 60Q40 72 10 64", "none", stroke="#6A5BB6", stroke_width=13, stroke_linecap="round"), at(-30, 18, path("M-26 -14L-24 -40L-6 -24Q0 -26 6 -24L24 -40L26 -14Q30 20 0 22Q-30 20 -26 -14Z", "#8A7BD6"), pen("M-16 -4q5 5 10 0M6 -4q5 5 10 0", INK, 3.6), path("M-4 5H4L0 9Z", "#FF9EAE"), pen("M0 9q-4 5 -8 2M0 9q4 5 8 2", INK, 2.6)), Z(38, -34, 14, "#fff"))
def bowl(sh): return disc(sh, "#2E5F72", "#7CC4B0", *(path(f"M{-r} -8A{r} {r*.62} 0 0 1 {r} -8", "none", stroke="#fff", stroke_width=5, opacity=o) for r, o in ((44, .55), (60, .35), (76, .2))), path("M-50 4H50Q46 48 14 52H-14Q-46 48 -50 4Z", sh.lin("#FFD98A", "#C9822E")), ell(0, 4, 50, 11, "#8A5520"), ell(0, 6, 41, 7, "#6B3F18"), pen("M-36 20Q-30 38 -16 42", "#FFF1C4", 5, opacity=.7), at(46, -30, rect(-6, -34, 12, 58, 6, "#8A5A44"), rect(-9, 12, 18, 22, 8, "#FC314C"), turn=28))
def piano(sh): return disc(sh, "#3A2F62", "#8C5AA8", at(0, 22, rect(-66, -30, 132, 74, 6, "#FFF9EC"), "".join(rect(-66+i*22-1, -30, 2, 74, 1, "#C9BBD6") for i in range(1, 6)), "".join(rect(-66+i*22-7, -30, 14, 42, 3, INK) for i in (1, 2, 4, 5)), rect(-70, -38, 140, 11, 5, "#FC314C")), pen("M-14 -26V-56L18 -64V-36", "#FFE08A", 6), circ(-21, -26, 8, "#FFE08A"), circ(11, -36, 8, "#FFE08A"))

# Weather
def w_sun(sh): return sun(sh, None, 48)
def w_moon(sh): return moon(sh, None, 46) + star(58, -54, 14) + star(-64, 40, 9)
def w_partly(sh): return at(24, -22, sun(sh, None, 36)) + at(-14, 28, cloud(sh, s=1.25))
def w_night(sh): return at(26, -24, moon(sh, None, 34)) + at(-14, 28, cloud(sh, "#E4E9FA", "#A9B4D8", 1.25))
def w_cloud(sh): return at(26, -26, cloud(sh, "#C9D3EA", "#A3B0D0", .9)) + at(-8, 18, cloud(sh, s=1.35))
def w_fog(sh): return at(0, -22, cloud(sh, s=1.15)) + "".join(rect(x, y, w, 13, 6.5, "#BCC8E2") for x, y, w in ((-70, 26, 118), (-40, 46, 112), (-62, 66, 84)))
def falling(sh, bits): return at(0, -24, cloud(sh, "#F4F7FF", "#A9B8DA", 1.35)) + bits
def w_drizzle(sh): return falling(sh, "".join(drop(sh, .38).replace("<g ", f'<g transform="translate({x} {y})"><g ', 1)+"</g>" for x, y in ((-34, 36), (0, 50), (34, 36))))
def w_rain(sh): return falling(sh, "".join(pen(f"M{x} {y}l-9 24", "#3E9BE8", 8) for x, y in ((-34, 26), (-4, 26), (26, 26), (52, 26), (-22, 58), (8, 58), (38, 58))))
def flake(x, y, s=1): return at(x, y, "".join(pen(f"M0 -13V13", "#8FCBFF", 5).replace("<path", f'<path transform="rotate({a})"') for a in (0, 60, 120)), s=s)
def w_snow(sh): return falling(sh, flake(-36, 40)+flake(4, 58)+flake(42, 38, .9))
def w_sleet(sh): return falling(sh, flake(-34, 44)+pen("M10 28l-9 24M48 28l-9 24", "#3E9BE8", 8)+flake(22, 66, .8))
def w_storm(sh): return at(0, -24, cloud(sh, "#8C93BC", "#565D8C", 1.35)) + path("M8 2L-22 44H-2L-14 82L30 32H8L20 2Z", sh.lin("#FFE48F", "#FFA63C")) + pen("M-46 28l-9 24M56 28l-9 24", "#3E9BE8", 8)

# Larger ones, for setup and empty screens, 300 x 260
def wide(draw):
    def make(): sh = Sheet(300, 260); sh.add(at(150, 130, draw(sh))); return sh
    return make
def hills(sh, a="#5B4AA0", b="#3B2F78"): return path("M-140 62Q-80 24 -10 54T140 44V84Q140 112 112 112H-112Q-140 112 -140 84Z", a) + path("M-140 88Q-60 58 30 84T140 78V84Q140 112 112 112H-112Q-140 112 -140 84Z", b)
def hello(sh): return at(0, 6, sun(sh, "happy", 62)) + hills(sh) + at(-98, -70, cloud(sh, s=.62)) + at(104, -38, cloud(sh, s=.5)) + star(70, -100, 11) + star(-46, -112, 8)
def doing(sh): return at(0, 4, sun(sh, "proud", 58)) + at(-104, -34, blocks(sh, ((0, 0, "+", "#8FCBFF", "#3E86E8", -10),)), s=.86) + at(106, -52, camera(sh), s=.52, turn=9) + at(-86, 70, shoe(sh), s=.7, turn=-8) + at(98, 58, glyph_card(sh), s=.8, turn=8)
def glyph_card(sh): return rect(-36, -36, 72, 72, 16, sh.lin("#8E95F5", "#5A5BC9")) + "".join(rect(-26+c*18, -26+r*18, 15, 15, 4, "#FFE08A" if (r+c) % 2 == 0 else "#fff", opacity=1 if (r+c) % 2 == 0 else .35) for r in range(3) for c in range(3))
def yours(sh): return at(0, 0, path("M0 -100Q44 -74 86 -76V-6Q82 62 0 104Q-82 62 -86 -6V-76Q-44 -74 0 -100Z", sh.lin("#7FE0C6", "#2B8F8A")), path("M0 -84Q38 -62 72 -62V-6Q68 50 0 86Z", "#fff", opacity=.14), at(0, 0, sun(sh, "asleep", 40)), at(0, 70, rect(-15, -6, 30, 24, 7, "#FFF3E4"), pen("M-9 -6V-13A9 9 0 0 1 9 -13V-6", "#FFF3E4", 6), circ(0, 5, 4, "#2B8F8A")))
def permission(sh): return at(-10, 4, phone(sh, at(0, 0, circ(0, 0, 0, "none")), 116, 206)) + at(-10, -34, rect(-66, -32, 132, 64, 18, "#fff"), at(-38, 0, sun(sh, None, 13, 10)), pen("M-10 -9H46M-10 9H28", "#C9B6D6", 8)) + at(-10, 52, bell_small(sh)) + pen("M70 -78Q92 -56 94 -26M86 -100Q122 -70 122 -26", "#FF9A62", 9)
def bell_small(sh): return path("M-34 24Q-25 15 -25 -6A25 25 0 0 1 25 -6Q25 15 34 24Z", sh.lin("#FFF1B8", "#FFC23C")) + rect(-38, 21, 76, 10, 5, "#F0A028") + circ(0, 37, 8, "#C9731E")
def ready(sh): return at(0, 0, sun(sh, "happy", 66)) + "".join(rect(x, y, 13, 21, 4, c, transform=f"rotate({t} {x} {y})") for x, y, c, t in ((-124, -70, "#FC314C", 20), (-96, 60, "#3E86E8", -30), (110, -80, "#2FA892", 35), (118, 40, "#8A5BE0", 12), (-60, -112, "#FFC23C", 50), (64, -108, "#FF7A7F", -20), (-128, 4, "#2FA892", 70), (76, 90, "#FFC23C", 15))) + star(-112, -28, 12, "#FFC23C") + star(104, 0, 14, "#FFC23C")
def no_alarm(sh):
    clock = pen("M-46 66L-58 84M46 66L58 84", "#4B4470", 13) + circ(-44, -58, 21, "#E33A58") + circ(44, -58, 21, "#E33A58") + circ(0, 8, 72, sh.lin("#FF7A7F", "#E33A58")) + circ(0, 8, 57, "#FFF9EC") + face("asleep", 12, 1.05) + rect(-9, -86, 18, 14, 6, "#4B4470")
    return shadow(94, 86) + clock + Z(82, -84, 24, "#FF9A8A") + Z(66, -52, 15, "#FFC9B8")
def no_night(sh): return at(0, -6, moon(sh, "asleep", 62, cap=True)) + at(-76, 66, cloud(sh, s=.85)) + at(74, 72, cloud(sh, s=.95)) + star(-104, -56, 12) + star(110, -30, 9) + star(-66, -100, 8)
def no_report(sh): return shadow(98, 100) + "".join(rect(x, 90-h, 38, h, 12, sh.lin(a, b)) for x, h, a, b in ((-104, 62, "#8FCBFF", "#3E86E8"), (-54, 104, "#7FE0C6", "#2FA892"), (-4, 82, "#C9A6FF", "#8A5BE0"))) + at(84, 14, sun(sh, "calm", 42)) + pen("M-86 4L-36 -42L16 -18L58 -58", "#FFC23C", 8)
def no_quotes(sh): return at(0, 6, book(sh), s=1.35) + star(-96, -70, 14, "#FFC23C") + star(90, -76, 10, "#FFC23C")
def awake(sh): return at(0, -12, sun(sh, "proud", 58)) + at(0, 66, rect(-104, -4, 208, 44, 22, "#fff", opacity=.95), pen("M-14 18L-3 28L18 6", "#2FA892", 9))
def gave_up(sh): return at(0, 0, sun(sh, "groggy", 54)) + at(-54, 46, cloud(sh, s=.9)) + at(64, 52, cloud(sh, s=.75))
def quick(sh): return shadow(98, 70) + rect(-13, -104, 26, 22, 7, "#4B4470") + at(0, 8, circ(0, 0, 82, sh.lin("#FFB765", "#F0703E")), circ(0, 0, 66, "#FFF9EC"), path("M0 0V-58A58 58 0 0 1 52 26Z", "#FC314C", opacity=.9), "".join(f'<g transform="rotate({a})">{rect(-3, -60, 6, 11, 3, "#4B4470")}</g>' for a in range(0, 360, 30)), circ(0, 0, 9, "#4B4470")) + pen("M66 -58L80 -72", "#4B4470", 13)

def medal(sh, a, b, *inner):
    """A scalloped medal on two ribbons."""
    edge = "".join(circ(round(76*math.cos(math.radians(t)), 1), round(76*math.sin(math.radians(t)) - 12, 1), 11, b) for t in range(0, 360, 20))
    return path("M-44 34L-58 96L-30 82L-12 98L0 44Z", "#E8475F") + path("M44 34L58 96L30 82L12 98L0 44Z", "#FC314C") + edge + circ(0, -12, 76, b) + circ(0, -12, 66, sh.lin(a, b)) + circ(0, -12, 66, "none", stroke="#fff", stroke_width=4, opacity=.45) + at(0, -12, *inner)
def flame(sh, s=1): return at(0, 0, path("M0 -46Q8 -20 26 -4Q42 14 30 34Q18 48 0 48Q-20 48 -31 32Q-40 12 -22 -6Q-20 8 -10 8Q-14 -22 0 -46Z", "#FFF3D6"), path("M2 4Q14 16 10 30Q6 40 -2 40Q-14 38 -14 26Q-12 18 -4 20Q-6 10 2 4Z", "#FF8650"), s=s)
badges = dict(first=lambda sh: medal(sh, "#FFD36E", "#F79A3C", sun(sh, "happy", 30, 10, "#FFF3D6")),
    days3=lambda sh: medal(sh, "#FFA98A", "#E8623E", at(0, -36, flame(sh, .42)), at(0, 36, label("3", 0, 0, 58))),
    days7=lambda sh: medal(sh, "#FF8E9E", "#D93A5C", at(0, -36, flame(sh, .42)), at(0, 36, label("7", 0, 0, 58))),
    days30=lambda sh: medal(sh, "#C9A6FF", "#7A4FD0", at(0, -36, flame(sh, .42)), at(0, 36, label("30", 0, 0, 58))),
    days100=lambda sh: medal(sh, "#6FC1F0", "#2B5FC4", at(0, -36, flame(sh, .42)), at(0, 36, label("100", 0, 0, 46))),
    early=lambda sh: medal(sh, "#5B62B8", "#2E2F6E", at(-8, 0, moon(sh, None, 30)), star(34, -26, 9, "#FFF3D6"), star(26, 22, 6, "#FFF3D6")),
    calm=lambda sh: medal(sh, "#8FCBFF", "#3E86E8", at(0, 2, bell_small(sh), s=.95), pen("M-38 36L38 -36", "#3E86E8", 15), pen("M-38 36L38 -36", "#fff", 8)),
    quick=lambda sh: medal(sh, "#FFE08A", "#F0A028", path("M10 -48L-28 8H-4L-12 48L30 -10H4L14 -48Z", "#fff")),
    weekend=lambda sh: medal(sh, "#7FE0C6", "#2B8F8A", at(-20, -8, sun(sh, None, 19, 10)), at(16, 14, moon(sh, None, 20))),
    brain=lambda sh: medal(sh, "#B7B0FF", "#5A5BC9", at(0, 2, blocks(sh, ((-19, 16, "7", "#FF9A8A", "#E8475F", -6), (20, 16, "+", "#FFD36E", "#F79A3C", 6), (0, -24, "?", "#7FE0C6", "#2FA892", 3))), s=.68)),
    routine=lambda sh: medal(sh, "#A9E6B8", "#3F9C62", at(0, -2, listed(sh), s=.6)),
    nights=lambda sh: medal(sh, "#8E95F5", "#3D3F9E", at(-4, 6, moon(sh, "asleep", 32, cap=True))))
def back(sh): return rect(-90, -90, 180, 180, 34, sh.lin("#FF9A8A", "#E8475F")) + rect(-74, -74, 148, 148, 24, "none", stroke="#fff", stroke_width=5, opacity=.4) + star(0, 0, 40, "#fff", opacity=.8)
def saved(sh): return at(0, 0, path("M-92 -44Q-92 -62 -74 -62H-30L-12 -42H74Q92 -42 92 -24V62Q92 80 74 80H-74Q-92 80 -92 62Z", sh.lin("#FFC98A", "#F27A5E")), rect(-78, -24, 156, 90, 12, "#FFF9EC"), path("M-92 0Q-92 -10 -80 -10H80Q92 -10 92 0V62Q92 80 74 80H-74Q-92 80 -92 62Z", sh.lin("#FFD36E", "#F79A3C")), at(0, 34, sun(sh, "calm", 24)), s=1.15) + star(-104, -84, 12, "#FFC23C") + star(112, -70, 9, "#FFC23C")
def vacation(sh):
    palm = pen("M52 62Q44 2 66 -52", "#8A5A44", 13) + "".join(path(d, c) for d, c in (("M66 -54Q18 -92 -14 -48Q30 -66 66 -54Z", "#2FA892"), ("M66 -54Q20 -56 14 -8Q38 -44 66 -54Z", "#237F74"), ("M66 -54Q104 -96 138 -54Q100 -68 66 -54Z", "#2FA892"), ("M66 -54Q110 -56 116 -8Q96 -44 66 -54Z", "#237F74"), ("M66 -54Q56 -100 92 -116Q74 -84 66 -54Z", "#43C2A8"))) + circ(60, -46, 8, "#C9731E") + circ(74, -44, 8, "#A85A1E")
    shades = path("M-34 -8H-3Q-3 14 -18 14Q-33 14 -34 -8Z", INK) + path("M3 -8H34Q33 14 18 14Q3 14 3 -8Z", INK) + pen("M-34 -8H34", INK, 6) + pen("M-27 -3L-21 6M10 -3L16 6", "#fff", 4, opacity=.6)
    smile = pen("M-13 24Q0 36 13 24", INK, 5)
    return at(-46, -30, sun(sh, None, 52), at(0, -8, shades, smile)) + path("M-134 62Q-60 34 20 46T134 62V84Q134 112 106 112H-106Q-134 112 -134 84Z", sh.lin("#FFE3A6", "#F2B46E")) + path("M-134 86Q-104 74 -74 86T-14 86T46 86T106 86T134 84Q134 112 106 112H-106Q-134 112 -134 86Z", "#3E9BE8") + palm + at(-30, 66, path("M-34 0L30 -14L36 -4L-26 12Z", "#FC314C"), path("M30 -14L48 -34L56 -28L36 -4Z", "#E8475F"), pen("M-22 8V20M26 -4V14", "#8A5A44", 5))
def listed(sh): return shadow(76, 54) + rect(-52, -66, 104, 138, 16, sh.lin("#8FCBFF", "#3E86E8")) + rect(-40, -50, 80, 110, 8, "#FFFDF4") + rect(-22, -78, 44, 22, 9, "#4B4470") + "".join(rect(-30, y, 16, 16, 5, c) + pen(f"M-4 {y+8}H28", "#C9B6D6", 6) for y, c in ((-36, "#2FA892"), (-6, "#2FA892"), (24, "#E4DEEE"))) + "".join(pen(f"M-26 {y+8}l3 4l6 -8", "#fff", 3) for y in (-36, -6))
def sunrise():
    """Stands for the moving sunrise in lists."""
    sh = Sheet(540, 1170); r = random.Random(3)
    sh.add(rect(0, 0, 540, 1170, 0, sh.lin((0, "#14173F"), (.3, "#4A3478"), (.52, "#D9617F"), (.68, "#FFB97A"), (1, "#FFD79A"))), "".join(circ(round(r.uniform(20, 520)), round(r.uniform(30, 420)), round(r.uniform(2, 5), 1), "#fff", opacity=.8) for _ in range(26)),
        circ(270, 760, 330, sh.rad((0, "#FFF0B8", .9), (1, "#FFF0B8", 0))), circ(270, 760, 120, "#FFF6D4"), "".join(f'<g transform="translate(270 760) rotate({a})">{rect(-9, -200, 18, 48, 9, "#FFE9A8")}</g>' for a in range(-75, 90, 25)),
        path("M0 850Q130 740 290 830T540 800V1170H0Z", "#A85E8C"), path("M0 950Q170 860 330 930T540 910V1170H0Z", "#6B4486"), path("M0 1050Q180 980 340 1040T540 1020V1170H0Z", "#33265A"))
    return sh

spots = {"feeling": dict(foggy=foggy, drowsy=drowsy, fair=fair, clear=clear, bright=bright),
    "habit": dict(early=early, pills=pills, stretch=stretch, water=lambda sh: at(0, 4, glass(sh), s=1.12), read=lambda sh: book(sh), quiet=calm_minute, other=spark),
    "step": dict(shower=shower, brush=brush, bed=bed, breakfast=breakfast, coffee=coffee, clothes=clothes, walk=walk, journal=journal, window=window, tidy=tidy, music=music, other=listed),
    "sound": dict(Surf=surf, Rain=rainy, Roof=roof, Stream=stream, Breeze=breeze, Fire=fire, Crickets=crickets, Fan=fan, Cabin=cabin, Heartbeat=heartbeat, Drone=drone, Thunder=thunder, Purr=purr, Bowl=bowl, Piano=piano,
        Noise=lambda sh: waves(sh, "#8FA3C9", "#5B6B94", (40, 66, 52, 74, 46, 70, 58, 72, 50, 38)), Pink=lambda sh: waves(sh, "#FFB3CC", "#E8627A", (84, 70, 74, 56, 60, 46, 48, 36, 34, 26)), Brown=lambda sh: waves(sh, "#D9A47A", "#8A5A44", (100, 82, 64, 50, 40, 32, 26, 20, 16, 12)),
        Classic=bell, Gentle=birds, Upbeat=upbeat, Loud=beacon, Own=own, Silent=silent),
    "badge": badges,
    "sky": dict(clear=w_sun, clearNight=w_moon, partly=w_partly, partlyNight=w_night, cloudy=w_cloud, fog=w_fog, drizzle=w_drizzle, rain=w_rain, snow=w_snow, sleet=w_sleet, storm=w_storm)}
wides = dict(hello=hello, doing=doing, yours=yours, permission=permission, ready=ready, noAlarm=no_alarm, noNight=no_night, noReport=no_report, noLines=no_quotes, awake=awake, gaveUp=gave_up, quick=quick, vacation=vacation, backup=saved)

# Pieces that move in the short demonstrations of the missions
WALK = (dict(head=(8, -74), neck=(2, -50), hip=(-4, -4), elbow1=(24, -30), hand1=(42, -44), elbow2=(-24, -30), hand2=(-34, -8), knee1=(22, 20), foot1=(20, 56), knee2=(-16, 26), foot2=(-44, 44)),
    dict(head=(8, -78), neck=(2, -54), hip=(-2, -8), elbow1=(-6, -28), hand1=(10, -10), elbow2=(8, -28), hand2=(20, -12), knee1=(8, 24), foot1=(-2, 56), knee2=(12, 18), foot2=(-12, 34)))
SQUAT = (dict(head=(4, -88), neck=(0, -64), hip=(-2, -14), elbow1=(24, -58), hand1=(50, -60), elbow2=(22, -52), hand2=(46, -52), knee1=(4, 22), foot1=(0, 58), knee2=(-6, 22), foot2=(-10, 58), toe=14),
    dict(head=(8, -62), neck=(4, -38), hip=(-26, 14), elbow1=(30, -34), hand1=(58, -36), elbow2=(28, -28), hand2=(54, -28), knee1=(20, 14), foot1=(4, 58), knee2=(12, 20), foot2=(-6, 58), toe=14))
def lens(sh): return at(-12, -12, pen("M44 44L84 82", "#7A3550", 20), pen("M44 44L84 82", "#A84A63", 11), circ(0, 0, 56, "#fff", opacity=.22), circ(0, 0, 56, "none", stroke="#FFF3E4", stroke_width=13), pen("M-36 -20A42 42 0 0 1 -14 -38", "#fff", 7, opacity=.8))
def hand(sh): return at(0, 20, path("M-10 -46A10 10 0 0 1 10 -46V-6L36 0Q50 4 48 18L42 54Q40 66 28 66H-8Q-18 66 -24 58L-46 24Q-50 14 -40 10Q-32 8 -26 16L-10 32Z", "#F2B48C"), pen("M10 -6V14M26 -3V16", "#D98F68", 4), rect(-14, 62, 48, 20, 8, "#FC314C"))
def label_card(sh): return rect(-62, -44, 124, 88, 14, sh.lin("#FFFFFF", "#F1E7DA")) + "".join(rect(x*1.0, -26, w, 52, 1, INK) for x, w in ((-44, 6), (-34, 3), (-27, 8), (-14, 3), (-7, 5), (3, 9), (16, 3), (23, 6), (34, 3), (40, 5)))
parts = dict(phone=lambda sh: phone(sh, at(0, 4, sun(sh, "happy", 17, 10)), 88, 152), mug=lambda sh: at(0, 14, mug(sh)), lens=lens, hand=hand, code=label_card, camera=camera, sun=lambda sh: sun(sh, "happy", 52),
    back=back, walkA=lambda sh: person(sh, WALK[0]), walkB=lambda sh: person(sh, WALK[1]), squatA=lambda sh: at(0, 14, person(sh, SQUAT[0], ("#FFB765", "#F0883E"), w=17)), squatB=lambda sh: at(0, 14, person(sh, SQUAT[1], ("#FFB765", "#F0883E"), w=17)))

def everything():
    """Name, picture, width in pixels, and whether it covers its whole area."""
    for name, (ground, draw) in missions.items(): yield "mission-"+name, tile(ground, draw), 900, True
    for ground in GROUNDS: yield "ground-"+ground, tile(ground), 900, True
    for name, draw in parts.items(): yield "part-"+name, spot(draw), 480, False
    for group, items in spots.items():
        for name, draw in items.items(): yield f"{group}-{name}", spot(draw), 360, False
    for name, draw in wides.items(): yield "scene-"+name, wide(draw), 900, False
    for name, draw in scenes.items(): yield "wall-"+name, draw, 1080, True
    yield "thumb-sunrise", sunrise, 260, True

ROOT = Path(__file__).parent.parent
SMALL = 260 # Width of the small copies of the backgrounds, for lists
WIDGET = {"wall-hills", "wall-night", "wall-ocean"}
def render(item):
    name, make, width, solid = item
    source = ROOT/"Art"/(name+".svg"); source.write_text(make().svg())
    data = subprocess.run(["rsvg-convert", "-w", str(width), str(source)], check=True, capture_output=True).stdout
    image = Image.open(io.BytesIO(data)); files = [(ROOT/"App/Assets.xcassets", image)]
    if name in WIDGET: files.append((ROOT/"Shared/Pictures.xcassets", image.resize((400, image.height*400//image.width), Image.LANCZOS)))
    small = image.resize((SMALL, image.height*SMALL//image.width), Image.LANCZOS) if name.startswith("wall-") else None
    if small: files.append((ROOT/"App/Assets.xcassets", small))
    for catalog, picture in files:
        name = item[0].replace("wall-", "thumb-" if picture is small else "widget-" if catalog.name == "Pictures.xcassets" else "wall-")
        folder = catalog/(name+".imageset"); shutil.rmtree(folder, ignore_errors=True); folder.mkdir(parents=True)
        if solid:
            # A little grain keeps the soft skies from showing steps.
            picture = picture.convert("RGB"); random.seed(name)
            grain = Image.frombytes("L", picture.size, random.randbytes(picture.width*picture.height)).point(lambda v: v*5//256).convert("RGB")
            ImageChops.subtract(ImageChops.add(picture, grain), Image.new("RGB", picture.size, (2, 2, 2))).save(folder/(name+".jpg"), quality=86, optimize=True, progressive=False)
        else: picture.save(folder/(name+".png"), optimize=True)
        file = next(folder.iterdir()).name
        (folder/"Contents.json").write_text(json.dumps({"images": [{"idiom": "universal", "filename": file}], "info": {"author": "xcode", "version": 1}}, indent=1))
    return item[0], image.convert("RGBA")

def sheet(pictures, out):
    """All drawings on one page, on the light and the dark ground of the app."""
    tiles = [p for p in pictures if p[0].startswith("mission")], [p for p in pictures if p[0].split("-")[0] in spots], [p for p in pictures if p[0].startswith("scene")], [p for p in pictures if p[0].startswith("wall")]
    rows = []
    for group, columns, size in zip(tiles, (5, 10, 6, 8), (330, 160, 270, 200)):
        for i in range(0, len(group), columns): rows.append((group[i:i+columns], size))
    page = Image.new("RGB", (1760, 4000), "#18181B"); y = 20
    for n, (row, size) in enumerate(rows):
        high = 0; x = 20
        for name, image in row:
            small = image.resize((size, image.height*size//image.width), Image.LANCZOS); page.paste(small, (x, y), small); x += size+14; high = max(high, small.height)
        y += high+14
    page.crop((0, 0, 1760, y+6)).save(out)

if __name__ == "__main__":
    for catalog in ("App/Assets.xcassets", "Shared/Pictures.xcassets"):
        (ROOT/catalog).mkdir(parents=True, exist_ok=True); (ROOT/catalog/"Contents.json").write_text('{"info":{"author":"xcode","version":1}}\n')
    with ThreadPoolExecutor() as pool: done = list(pool.map(render, everything()))
    if len(sys.argv) > 1: sheet(done, sys.argv[1])
    print(len(done), "pictures")
