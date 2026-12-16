#!/usr/bin/env python3
"""Generates the FireGecko logo (SVG): a fire gecko curled around a globe.

Usage: make_logo.py <output.svg> [--transparent]
"""
import math
import sys

S = 1024
C = S / 2
R = 392          # radius of the gecko's spine
START = -62      # degrees, neck (screen coordinates: y down)
SPAN = 292       # body goes clockwise from the neck to the tail tip


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c1, c2, t):
    a = [int(c1[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(c2[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(lerp(x, y, t)):02x}" for x, y in zip(a, b))


def angle(t):
    return math.radians(START + SPAN * t)


def point(t, offset=0.0):
    a = angle(t)
    r = R + offset
    return (C + r * math.cos(a), C + r * math.sin(a))


def width(t):
    if t < 0.12:
        return lerp(92, 122, t / 0.12)
    if t < 0.36:
        return 122
    return lerp(122, 4, ((t - 0.36) / 0.64) ** 0.9)


def body_color(t):
    stops = [(0.0, "#8ee03c"), (0.4, "#4cc23a"), (0.55, "#9bd630"), (0.68, "#ffd21f"),
             (0.82, "#ff9a1a"), (1.0, "#ff5a14")]
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            return mix(c0, c1, (t - t0) / (t1 - t0))
    return stops[-1][1]


def fmt(points):
    return " ".join(f"{x:.1f},{y:.1f}" for x, y in points)


def ribbon(t0, t1, steps):
    outer, inner = [], []
    for i in range(steps + 1):
        t = lerp(t0, t1, i / steps)
        w = width(t) / 2
        outer.append(point(t, w))
        inner.append(point(t, -w))
    return outer + inner[::-1]


def flame(t, length, spread, color, side, curl=0.28):
    """A flame tongue leaving the tail edge, swept backwards (towards the neck)."""
    a = angle(t)
    normal = (math.cos(a) * side, math.sin(a) * side)
    back = (math.sin(a), -math.cos(a))  # opposite of the clockwise direction
    base = point(t, side * width(t) * 0.25)
    half = length * spread

    def world(u, v):
        return (base[0] + back[0] * u + normal[0] * v, base[1] + back[1] * u + normal[1] * v)

    pts = [world(-half, 0), world(-half * 1.7, length * 0.5), world(-half * 0.2 + curl * length * 0.5, length * 0.8),
           world(curl * length, length), world(half * 1.1 + curl * length * 0.3, length * 0.7),
           world(half * 1.5, length * 0.3), world(half, 0)]
    (x0, y0), (a1, b1), (a2, b2), (xt, yt), (a3, b3), (a4, b4), (x1, y1) = pts
    return (f'<path d="M{x0:.1f},{y0:.1f} C{a1:.1f},{b1:.1f} {a2:.1f},{b2:.1f} {xt:.1f},{yt:.1f} '
            f'C{a3:.1f},{b3:.1f} {a4:.1f},{b4:.1f} {x1:.1f},{y1:.1f} Z" fill="{color}"/>')


def leg(t, side):
    """A short leg with three round toes; side=1 outside the ring, -1 inside."""
    a = angle(t)
    base = point(t, side * width(t) * 0.35)
    direction = (math.cos(a) * side, math.sin(a) * side)
    forward = (-math.sin(a), math.cos(a))
    knee = (base[0] + direction[0] * 46 + forward[0] * 14, base[1] + direction[1] * 46 + forward[1] * 14)
    foot = (knee[0] + forward[0] * 22 + direction[0] * 8, knee[1] + forward[1] * 22 + direction[1] * 8)
    parts = [f'<path d="M{base[0]:.1f},{base[1]:.1f} L{knee[0]:.1f},{knee[1]:.1f} L{foot[0]:.1f},{foot[1]:.1f}" '
             f'fill="none" stroke="#45b53a" stroke-width="40" stroke-linecap="round" stroke-linejoin="round"/>']
    for k in (-1, 0, 1):
        spread = math.radians(32 * k)
        dx = forward[0] * math.cos(spread) + direction[0] * math.sin(spread)
        dy = forward[1] * math.cos(spread) + direction[1] * math.sin(spread)
        parts.append(f'<circle cx="{foot[0] + dx * 26:.1f}" cy="{foot[1] + dy * 26:.1f}" r="13" fill="#45b53a"/>')
    return "\n".join(parts)


def head():
    t = -0.045
    a = angle(t)
    center = point(t, 4)
    forward = (math.sin(a), -math.cos(a))  # counter-clockwise, towards the tail tip
    rot = math.degrees(math.atan2(forward[1], forward[0]))
    eye = (center[0] + math.cos(a) * 30 + forward[0] * 6, center[1] + math.sin(a) * 30 + forward[1] * 6)
    smile_a = (center[0] + forward[0] * 40 - math.cos(a) * 18, center[1] + forward[1] * 40 - math.sin(a) * 18)
    smile_b = (center[0] + forward[0] * 92 - math.cos(a) * 6, center[1] + forward[1] * 92 - math.sin(a) * 6)
    smile_c = (center[0] + forward[0] * 70 - math.cos(a) * 34, center[1] + forward[1] * 70 - math.sin(a) * 34)
    return f'''<g>
  <ellipse cx="{center[0]:.1f}" cy="{center[1]:.1f}" rx="118" ry="80" transform="rotate({rot:.1f} {center[0]:.1f} {center[1]:.1f})" fill="#8ee03c"/>
  <ellipse cx="{center[0] + forward[0] * 28:.1f}" cy="{center[1] + forward[1] * 28:.1f}" rx="84" ry="60" transform="rotate({rot:.1f} {center[0]:.1f} {center[1]:.1f})" fill="#9de84a"/>
  <circle cx="{eye[0]:.1f}" cy="{eye[1]:.1f}" r="31" fill="#ffffff"/>
  <circle cx="{eye[0] + forward[0] * 9:.1f}" cy="{eye[1] + forward[1] * 9:.1f}" r="18" fill="#10240c"/>
  <circle cx="{eye[0] + forward[0] * 14 - 6:.1f}" cy="{eye[1] + forward[1] * 14 - 8:.1f}" r="6" fill="#ffffff"/>
  <path d="M{smile_a[0]:.1f},{smile_a[1]:.1f} Q{smile_c[0]:.1f},{smile_c[1]:.1f} {smile_b[0]:.1f},{smile_b[1]:.1f}" fill="none" stroke="#1f6e1c" stroke-width="7" stroke-linecap="round"/>
</g>'''


def globe():
    r = 268
    continents = [
        "M-150,-120 C-90,-190 10,-170 30,-110 C50,-60 -20,-40 -10,10 C0,60 -70,90 -110,60 C-160,20 -200,-60 -150,-120 Z",
        "M60,-200 C120,-215 180,-170 200,-110 C150,-120 110,-90 70,-120 C40,-140 30,-185 60,-200 Z",
        "M70,-20 C130,-50 210,-20 220,40 C230,110 170,170 110,150 C60,135 80,80 50,50 C25,25 30,0 70,-20 Z",
        "M-60,120 C-20,100 20,130 10,170 C0,215 -60,230 -90,200 C-115,175 -100,135 -60,120 Z",
    ]
    paths = "\n".join(f'    <path d="{d}" fill="#7cc8ff" opacity="0.9"/>' for d in continents)
    return f'''<g>
  <circle cx="{C}" cy="{C}" r="{r}" fill="url(#ocean)"/>
  <g transform="translate({C} {C})" clip-path="url(#globeClip)">
{paths}
  </g>
  <circle cx="{C}" cy="{C}" r="{r}" fill="url(#shine)"/>
</g>'''


def main():
    out = sys.argv[1]
    transparent = "--transparent" in sys.argv
    parts = []
    parts.append(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}" width="{S}" height="{S}">
<defs>
  <radialGradient id="bg" cx="50%" cy="45%" r="75%">
    <stop offset="0" stop-color="#16408f"/>
    <stop offset="1" stop-color="#081a45"/>
  </radialGradient>
  <radialGradient id="ocean" cx="40%" cy="35%" r="75%">
    <stop offset="0" stop-color="#3fa2ff"/>
    <stop offset="1" stop-color="#0c4fbf"/>
  </radialGradient>
  <radialGradient id="shine" cx="35%" cy="28%" r="70%">
    <stop offset="0" stop-color="#ffffff" stop-opacity="0.35"/>
    <stop offset="0.45" stop-color="#ffffff" stop-opacity="0"/>
    <stop offset="1" stop-color="#000000" stop-opacity="0.25"/>
  </radialGradient>
  <clipPath id="globeClip"><circle cx="0" cy="0" r="268"/></clipPath>
</defs>''')
    if not transparent:
        parts.append(f'<rect width="{S}" height="{S}" fill="url(#bg)"/>')
    parts.append(globe())

    # Flames along the tail, swept back: red-orange, orange, then yellow cores.
    layers = [
        ("#ff4d12", [(0.57, 95), (0.66, 118), (0.75, 132), (0.84, 128), (0.92, 110)], 0.26),
        ("#ff8c1a", [(0.59, 70), (0.68, 90), (0.77, 100), (0.86, 96), (0.94, 80)], 0.24),
        ("#ffd21f", [(0.61, 42), (0.70, 56), (0.79, 62), (0.88, 58)], 0.22),
    ]
    for color, tongues, spread in layers:
        for t, length in tongues:
            parts.append(flame(t, length, spread, color, 1))
    for t, length in [(0.64, 55), (0.76, 62), (0.87, 55)]:
        parts.append(flame(t, length, 0.28, "#ff8c1a", -1, curl=0.2))
    # The tail ends in a flame.
    parts.append(flame(0.975, 150, 0.22, "#ff4d12", 1, curl=0.75))
    parts.append(flame(0.975, 100, 0.2, "#ffb81c", 1, curl=0.65))

    # Legs under the body.
    for t in (0.07, 0.33):
        parts.append(leg(t, 1))
        parts.append(leg(t, -1))

    # Body: short segments so the colour runs from green to fire along the tail.
    steps = 140
    for i in range(steps):
        t0, t1 = i / steps, min(1.0, (i + 1.6) / steps)
        parts.append(f'<polygon points="{fmt(ribbon(t0, t1, 2))}" fill="{body_color((t0 + t1) / 2)}"/>')
    # Back spots.
    for t, r in [(0.04, 13), (0.12, 16), (0.19, 13), (0.26, 16), (0.33, 13), (0.40, 12), (0.47, 10)]:
        x, y = point(t, width(t) * 0.2)
        parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="#2a8a2c" opacity="0.85"/>')

    parts.append(head())
    parts.append("</svg>")
    with open(out, "w") as handle:
        handle.write("\n".join(parts))


if __name__ == "__main__":
    main()
