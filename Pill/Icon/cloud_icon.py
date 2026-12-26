# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Draws Haze's app icon: a small talking cloud whose underside turns to mist.

    uv run Pill/Icon/cloud_icon.py          # haze.svg here, the icon and the character in the app

1. The cloud is four circles, stepped to a grid.
2. Its shade is a tone from 1 (white) to 0 (sky) that falls along an arc.
3. The tone becomes a checkerboard: holes grow in the white until half is gone,
   then the white squares left over shrink, then drop out one by one.
4. The face and the three voice lines are smooth shapes on top.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
SKY, WHITE, NAVY = "#8FB4DE", "#FFFFFF", "#14263D"

# The cloud: (x, y, radius).
PUFFS = [(489, 457, 224), (296, 584, 185), (675, 476, 109), (702, 601, 99)]
# Below this line the cloud is the mist's own round belly.
WAIST = 600
BELLY = dict(x=457, y=600, rx=344, ry=226)

# The dither: squares to the side, and the smallest dot before dots drop out.
CELL = SIZE / 80
SMALLEST_DOT = 8
SMALLEST_HOLE = 5
# Half tone lies on y = ARC_Y - ARC_BEND * (x - ARC_X)²; these are the tones above and below it.
ARC_X, ARC_Y, ARC_BEND = 475, 702, 0.00063
TONES = [(-70, 1.0), (-55, 0.95), (-30, 0.75), (0, 0.5), (26, 0.25), (52, 0.10), (85, 0.035), (125, 0.008)]

# The face: ellipses (x, y, long, short, degrees), and a drop for the mouth.
EYES = [(552, 482, 37.5, 25.5, -74), (703.5, 472, 35.5, 22.5, -77)]
MOUTH = "M 619 573 C 619 553 644 539 664 539 C 670 539 673 543 671.5 549 C 667 570 655 593 637 593 C 626 593 619 584 619 573 Z"
# The voice: (thin end x, y, radius, thick end x, y, radius).
LINES = [(834, 472, 12, 892, 428, 15.5), (852, 524, 12, 922, 513, 15.5), (846, 577, 12, 893, 599, 14.5)]


# The part of the icon the app's cloud character is cut from; CloudBuddy.swift counts from its corner.
BODY = (96, 220, 816, 836)


def in_cloud(x, y):
    if y > WAIST:
        return ((x - BELLY["x"]) / BELLY["rx"]) ** 2 + ((y - BELLY["y"]) / BELLY["ry"]) ** 2 < 1
    return any((x - px) ** 2 + (y - py) ** 2 < r * r for px, py, r in PUFFS) or (y > 470 and 280 < x < 700)


def tone(x, y):
    """How white the cloud is here, 0…1."""
    side = (x - ARC_X) / 335
    # The shade is a little tighter toward the ends of the cloud.
    drop = (y - (ARC_Y - ARC_BEND * (x - ARC_X) ** 2)) / (1 - 0.25 * min(side * side, 1))
    if drop <= TONES[0][0]:
        return 1.0
    for (y0, t0), (y1, t1) in zip(TONES, TONES[1:]):
        if drop <= y1:
            return t0 + (t1 - t0) * (drop - y0) / (y1 - y0)
    return 0.0


def square(x, y, side):
    """A square around a point, on whole pixels so its edges stay sharp."""
    if side > CELL - 1:
        # A full cell: share its neighbours' edges, or hairlines show between them.
        return tuple(round(edge) for edge in (x - CELL / 2, y - CELL / 2, x + CELL / 2, y + CELL / 2))
    left, top, side = round(x - side / 2), round(y - side / 2), round(side)
    return left, top, left + side, top + side


def scatter(a, b):
    """A threshold 0…1 per dot, spread evenly but without rows (the R2 sequence)."""
    return (a * 0.7548776662 + b * 0.5698402910) % 1


def dither():
    """The white cloud as rows of rectangles, its holes, and the loose dots."""
    half, count = CELL / 2, round(SIZE / CELL)
    white, holes, dots = set(), [], []
    for row in range(count):
        for column in range(count):
            x, y = (column + 0.5) * CELL, (row + 0.5) * CELL
            light, even = tone(x, y), (row + column) % 2 == 0
            if light >= 0.5:
                # Quarter cells, so the outline steps finer than the checkerboard.
                white |= {(2 * column + i, 2 * row + j) for i in (0, 1) for j in (0, 1)
                          if (even or light > 0.5) and in_cloud(x + (i - 0.5) * half, y + (j - 0.5) * half)}
                hole = CELL * math.sqrt(2 * (1 - light))
                if not even and hole >= SMALLEST_HOLE and in_cloud(x, y):
                    holes.append(square(x, y, hole))
            elif even and in_cloud(x, y):
                dot = CELL * math.sqrt(2 * light)
                if dot < SMALLEST_DOT:
                    # Too small to shrink further: fewer dots instead.
                    share = light / (0.5 * (SMALLEST_DOT / CELL) ** 2)
                    if share <= scatter((row + column) // 2, (row - column) // 2):
                        continue
                    dot = SMALLEST_DOT
                dots.append(square(x, y, dot))
    runs = []
    for row in sorted({r for _, r in white}):
        columns = sorted(c for c, r in white if r == row)
        start = previous = columns[0]
        for column in columns[1:] + [None]:
            if column != previous + 1 if column is not None else True:
                runs.append((round(start * half), round(row * half), round((previous + 1) * half), round((row + 1) * half)))
                start = column
            previous = column
    return runs, holes, dots


def tapered(x0, y0, r0, x1, y1, r1, steps=24):
    """A line with round ends of two sizes, as a polygon."""
    angle, lean = math.atan2(y1 - y0, x1 - x0), math.acos((r0 - r1) / math.hypot(x1 - x0, y1 - y0))
    thick = [angle - lean + 2 * lean * i / steps for i in range(steps + 1)]
    thin = [angle + lean + 2 * (math.pi - lean) * i / steps for i in range(steps + 1)]
    return [(x1 + r1 * math.cos(a), y1 + r1 * math.sin(a)) for a in thick] + \
           [(x0 + r0 * math.cos(a), y0 + r0 * math.sin(a)) for a in thin]


def ellipse(x, y, long, short, degrees, steps=96):
    turn = math.radians(degrees)
    for i in range(steps):
        a = 2 * math.pi * i / steps
        u, v = long * math.cos(a), short * math.sin(a)
        yield x + u * math.cos(turn) - v * math.sin(turn), y + u * math.sin(turn) + v * math.cos(turn)


def curve(path, steps=24):
    """The points of an SVG path made of M, C and Z."""
    words, points = path.split(), []
    i = 0
    while i < len(words):
        if words[i] == "M":
            points.append((float(words[i + 1]), float(words[i + 2])))
            i += 3
        elif words[i] == "C":
            (x0, y0), n = points[-1], [float(w) for w in words[i + 1:i + 7]]
            for s in range(1, steps + 1):
                t, u = s / steps, 1 - s / steps
                points.append(tuple(u ** 3 * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t ** 3 * p3
                                    for p0, p1, p2, p3 in ((x0, n[0], n[2], n[4]), (y0, n[1], n[3], n[5]))))
            i += 7
        else:
            i += 1
    return points


def svg(runs, holes, dots):
    def boxes(items):
        return "".join(f"M{l} {t}H{r}V{b}H{l}Z" for l, t, r, b in items)

    lines = "".join("M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in tapered(*line)) + "Z" for line in LINES)
    eyes = "".join(f'<ellipse cx="{x}" cy="{y}" rx="{a}" ry="{b}" transform="rotate({d} {x} {y})"/>' for x, y, a, b, d in EYES)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {SIZE} {SIZE}">
<rect width="{SIZE}" height="{SIZE}" fill="{SKY}"/>
<g shape-rendering="crispEdges"><path id="cloud" fill="{WHITE}" d="{boxes(runs)}"/>
<path id="holes" fill="{SKY}" d="{boxes(holes)}"/>
<path id="mist" fill="{WHITE}" d="{boxes(dots)}"/></g>
<path id="voice" fill="{WHITE}" d="{lines}"/>
<g id="face" fill="{NAVY}">{eyes}<path d="{MOUTH}"/></g>
</svg>
"""


def png(runs, holes, dots, scale=4):
    image = Image.new("RGB", (SIZE * scale,) * 2, SKY)
    draw = ImageDraw.Draw(image)
    for items, colour in ((runs, WHITE), (holes, SKY), (dots, WHITE)):
        for l, t, r, b in items:
            draw.rectangle((l * scale, t * scale, r * scale - 1, b * scale - 1), fill=colour)
    shapes = [(tapered(*line), WHITE) for line in LINES] + [(ellipse(*eye), NAVY) for eye in EYES] + [(curve(MOUTH), NAVY)]
    for points, colour in shapes:
        draw.polygon([(x * scale, y * scale) for x, y in points], fill=colour)
    return image.resize((SIZE, SIZE), Image.Resampling.BOX)


def body(runs, holes, dots):
    """The cloud alone on nothing, for the app to draw a moving face on."""
    image = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    draw = ImageDraw.Draw(image)
    for items, colour in ((runs, WHITE), (holes, (255, 255, 255, 0)), (dots, WHITE)):
        for l, t, r, b in items:
            draw.rectangle((l, t, r - 1, b - 1), fill=colour)
    return image.crop(BODY)


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    layers = dither()
    (here / "haze.svg").write_text(svg(*layers))
    assets = here.parent / "App/Assets.xcassets"
    png(*layers).save(assets / "AppIcon.appiconset/icon.png", optimize=True)
    body(*layers).save(assets / "CloudBody.imageset/body.png", optimize=True)
    print(f"{len(layers[1])} holes, {len(layers[2])} dots, svg {(here / 'haze.svg').stat().st_size // 1024} KB")
