#!/usr/bin/env python3
"""PulseHealth Figure 2: end-to-end sequence, one bedside reading -> nurse dashboard -> ack or escalation.

One spec -> SVG (for the PNG in the report) + draw.io (editable), same style as build.py.
Usage: python3 -I sequence.py <icons_dir> <out_dir>
"""
import base64, html, sys, pathlib

ICONS = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2]); OUT.mkdir(parents=True, exist_ok=True)
NAME = "pulsehealth-alert-sequence"

FONT = "Segoe UI, Open Sans, Noto Sans, Arial, sans-serif"
BLUE = "#0078D4"; INK = "#1b1b1b"; MUT = "#5c5c5c"; LINE = "#3c3c3c"

ICON = {
    "devices": "intune/10332-icon-service-Devices.svg",
    "users":   "identity/10230-icon-service-Users.svg",
    "eh":      "analytics/00039-icon-service-Event-Hubs.svg",
    "sb":      "integration/10836-icon-service-Azure-Service-Bus.svg",
    "app":     "other/02884-icon-service-Worker-Container-App.svg",
    "redis":   "databases/10137-icon-service-Cache-Redis.svg",
    "cosmos":  "databases/10121-icon-service-Azure-Cosmos-DB.svg",
    "storage": "storage/10086-icon-service-Storage-Accounts.svg",
    "rg":      "general/10007-icon-service-Resource-Groups.svg",
}
B64 = {k: base64.b64encode((ICONS / v).read_bytes()).decode() for k, v in ICON.items()}

# ---------------------------------------------------------------- spec
X0, DX = 140, 182
lanes = [  # key, icon, title, subtitle
    ("mon",    "devices", "Bedside monitor", "via ward gateway"),
    ("eh",     "eh",      "Event Hubs", "telemetry · 16 partitions"),
    ("proc",   "app",     "vitals-processor", "Container App"),
    ("redis",  "redis",   "Managed Redis", "hot state · board"),
    ("sb",     "sb",      "Service Bus", "topic alerts"),
    ("alert",  "app",     "alert-service", "Container App"),
    ("cosmos", "cosmos",  "Cosmos DB", "alerts container"),
    ("blob",   "storage", "Storage account", "checkpoints · audit"),
    ("nurse",  "users",   "Nurse dashboard", "browser · SSE"),
]
LX = {k: X0 + i * DX for i, (k, *_r) in enumerate(lanes)}
W = LX["nurse"] + 150
HEAD_Y = 92          # icon centre
TOP = 170            # first phase band
ROW = 34

# steps: ("msg", from, to, label, style) | ("self", lane, label) | ("phase", title)
#        | ("frame", kind, guard, lanes(lo, hi)) | ("else", guard) | ("end",) | ("note", lane, text)
steps = [
    ("phase", "1 · Ingest and score"),
    ("msg", "mon", "eh", "send reading · AMQP · partition key = patientRef", "data"),
    ("msg", "eh", "proc", "deliver batch · consumer group processor", "data"),
    ("self", "proc", "check schema"),
    ("frame", "opt", "[schema invalid]", ("proc", "sb")),
    ("msg", "proc", "sb", "send to queue telemetry-invalid, stop", "async"),
    ("end",),
    ("msg", "proc", "redis", "SET NX dedupe:{device}:{seq} · 10 min", "data"),
    ("msg", "redis", "proc", "first time? (repeat → drop)", "reply"),
    ("self", "proc", "plausibility check, score NEWS2"),
    ("msg", "proc", "redis", "SET NX gate:{patient}:{type}:{severity} · 2 min", "data"),
    ("phase", "2 · Alert first, slow writes after"),
    ("msg", "proc", "sb", "publish alert to topic alerts", "data"),
    ("msg", "proc", "redis", "save latest vitals", "async"),
    ("msg", "proc", "blob", "checkpoint offsets every 5 s", "async"),
    ("phase", "3 · Deliver to the ward"),
    ("msg", "sb", "alert", "deliver · subscription dashboard · peek-lock", "data"),
    ("msg", "alert", "redis", "SET NX board:seen:{id}, add to board:open", "data"),
    ("msg", "alert", "redis", "PUBLISH board:events RECEIVED", "data"),
    ("msg", "redis", "alert", "fan-out to every replica", "reply"),
    ("msg", "alert", "nurse", "SSE event: new alert", "data"),
    ("note", "nurse", "355 ms from step 1 (local test)"),
    ("msg", "alert", "cosmos", "save alert", "async"),
    ("msg", "alert", "blob", "audit ALERT_RECEIVED · WORM", "async"),
    ("msg", "alert", "sb", "complete message (5 failures → dead-letter)", "ctrl"),
    ("phase", "4 · Acknowledge or escalate"),
    ("frame", "alt", "[nurse acknowledges]", ("redis", "nurse")),
    ("msg", "nurse", "alert", "POST /api/alerts/{id}/ack · Entra ID sign-in", "data"),
    ("msg", "alert", "redis", "state ACKED, remove from board:open, PUBLISH", "data"),
    ("msg", "alert", "nurse", "SSE ACKED to every dashboard", "data"),
    ("msg", "alert", "cosmos", "save", "async"),
    ("msg", "alert", "blob", "audit ALERT_ACKED (who, when)", "async"),
    ("else", "[no acknowledgement within 60 s]"),
    ("self", "alert", "escalation sweep every 10 s"),
    ("msg", "alert", "redis", "SET NX board:escalated:{id}, state ESCALATED", "data"),
    ("msg", "alert", "nurse", "SSE ESCALATED · charge nurse paged", "data"),
    ("msg", "alert", "cosmos", "save", "async"),
    ("msg", "alert", "blob", "audit ALERT_ESCALATED", "async"),
    ("end",),
]

ESTYLE = {"data": (LINE, "", 1.5), "async": (LINE, "6 4", 1.4), "ctrl": ("#6b6b6b", "2 3", 1.3), "reply": ("#6b6b6b", "4 3", 1.2)}

# ---------------------------------------------------------------- primitives (rendered to SVG and draw.io)
prims = []   # (kind, layer, data)
def rect(x, y, w, h, fill, stroke, dash="", rx=6, layer=0): prims.append(("rect", layer, (x, y, w, h, fill, stroke, dash, rx)))
def text(x, y, s, size=12, weight=400, fill=INK, anchor="middle", halo=None, layer=3): prims.append(("text", layer, (x, y, s, size, weight, fill, anchor, halo)))
def line(pts, st, arrow=True, layer=2): prims.append(("line", layer, (pts, st, arrow)))
def image(cx, cy, s, key, layer=3): prims.append(("img", layer, (cx, cy, s, key)))
def badge(cx, cy, t, layer=4): prims.append(("badge", layer, (cx, cy, t)))

# lane headers: ward | Azure | ward
rect(X0 - 80, 20, 160, 128, "#ffffff", "#b8b8b8")
text(X0 - 70, 40, "Hospital ward", 12, 600, INK, "start")
rect(LX["eh"] - 85, 20, LX["blob"] - LX["eh"] + 170, 128, "#f7fbff", "#7fb2e5")
image(LX["eh"] - 66, 35, 16, "rg")
text(LX["eh"] - 54, 40, "Azure · Central India · rg-pulse-prod-ci", 12, 600, INK, "start")
rect(LX["nurse"] - 80, 20, 160, 128, "#ffffff", "#b8b8b8")
text(LX["nurse"] - 70, 40, "Hospital ward", 12, 600, INK, "start")
for k, ic, t, sub in lanes:
    image(LX[k], HEAD_Y, 40, ic)
    text(LX[k], HEAD_Y + 36, t, 12, 600, INK)
    text(LX[k], HEAD_Y + 50, sub, 10.5, 400, MUT)

# walk the steps
y = TOP
n = 0
bands, frames, acts = [], [], {}
band = None
frame_stack = []
def act(lane, yy):
    a = acts.setdefault(lane, [])
    if a and yy - a[-1][1] <= ROW + 2: a[-1][1] = yy
    else: a.append([yy, yy])
for s in steps:
    k = s[0]
    if k == "phase":
        if band: band[2] = y - 6
        y += 12
        band = [s[1], y - 6, None]; bands.append(band)
        y += 44
    elif k == "frame":
        lo, hi = s[3]
        f = {"kind": s[1], "guards": [(s[2], y)], "x0": LX[lo] - 70, "x1": LX[hi] + 70, "y0": y - 4}
        frame_stack.append(f); frames.append(f)
        y += 30
    elif k == "else":
        y += 4
        frame_stack[-1]["guards"].append((s[1], y)); y += 30
    elif k == "end":
        f = frame_stack.pop(); f["y1"] = y - 8; y += 8
    elif k == "msg":
        _, a, b, lab, st = s
        n += 1
        xa, xb = LX[a], LX[b]
        d = 1 if xb > xa else -1
        sx, ex = xa + 6 * d, xb - 6 * d
        line([(sx, y), (ex, y)], st)
        text(sx + 30 * d, y - 6, lab, 11, 400, INK if st == "data" else MUT, "start" if d > 0 else "end", "#ffffff")
        badge(sx + 16 * d, y, str(n))
        if a in ("proc", "alert"): act(a, y)
        if b in ("proc", "alert"): act(b, y)
        y += ROW
    elif k == "self":
        _, a, lab = s
        n += 1
        x = LX[a] + 6
        line([(x, y - 6), (x + 34, y - 6), (x + 34, y + 10), (x, y + 10)], "data")
        text(x + 42, y + 6, lab, 11, 400, INK, "start", "#ffffff")
        badge(x + 34, y - 6, str(n))
        act(a, y - 6); act(a, y + 10)
        y += ROW + 6
    elif k == "note":
        x = LX[s[1]] - 215
        prims.append(("note", 3, (x, y - 24, 200, 22, s[2])))
        y += 4
band[2] = y + 4
BOTTOM = y + 14

for i, (t, y0, y1) in enumerate(bands):
    rect(16, y0, W - 32, y1 - y0, "#f3f7fc" if i % 2 == 0 else "#ffffff", "#d6e2f0", "", 4, layer=-1)
    text(28, y0 + 19, t, 12.5, 700, BLUE, "start", layer=3)
for k_, *_r in lanes:
    line([(LX[k_], HEAD_Y + 58), (LX[k_], BOTTOM)], "life", arrow=False, layer=0)
for lane, spans in acts.items():
    for a, b in spans:
        rect(LX[lane] - 5, a - 10, 10, b - a + 20, "#ffffff", "#8378de", "", 1, layer=1)
for f in frames:
    rect(f["x0"], f["y0"], f["x1"] - f["x0"], f["y1"] - f["y0"], "none", "#555555", "", 2, layer=1)
    prims.append(("tag", 3, (f["x0"], f["y0"], f["kind"])))
    for gi, (g, gy) in enumerate(f["guards"]):
        if gi:
            line([(f["x0"], gy - 4), (f["x1"], gy - 4)], "sep", arrow=False, layer=1)
        text(f["x0"] + (56 if gi == 0 else 10), gy + 13, g, 11.5, 600, INK, "start", "#ffffff")

# legend
LY = BOTTOM + 34
text(20, LY, "Lines", 13, 700, INK, "start")
for i, (st, t) in enumerate([("data", "Call or message on the alert path"), ("async", "Background write, off the alert path"),
                             ("reply", "Reply"), ("ctrl", "Control: settle the message")]):
    xx = 20 + i * 330
    line([(xx, LY + 20), (xx + 46, LY + 20)], st)
    text(xx + 56, LY + 24, t, 11.5, 400, INK, "start")
rect(20, LY + 40, 10, 18, "#ffffff", "#8378de", "", 1)
text(40, LY + 54, "Container App is busy with the message", 11.5, 400, INK, "start")
text(350, LY + 54, "opt / alt: UML frames for the optional and either-or paths", 11.5, 400, INK, "start")
text(W - 20, LY + 54, "Icons: Microsoft Azure Architecture Icons", 10.5, 400, MUT, "end")
H = LY + 76

# ---------------------------------------------------------------- SVG
def esc(s): return html.escape(s, quote=True)
DASH = {"life": ("#a0a0a0", "4 4", 1.1, ), "sep": ("#555555", "6 4", 1.1)}
def stroke_of(st):
    if st in DASH: return DASH[st]
    c, d, w = ESTYLE[st]; return (c, d, w)

out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}">',
       '<defs>'
       f'<marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{LINE}"/></marker>'
       f'<marker id="ao" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto"><path d="M0,0 L10,5 L0,10" fill="none" stroke="#6b6b6b" stroke-width="1.4"/></marker>'
       '</defs>',
       f'<rect width="{W}" height="{H}" fill="#ffffff"/>']
for kind, layer, d in sorted(prims, key=lambda p: p[1]):
    if kind == "rect":
        x, y, w, h, fill, st, dash, rx = d
        da = f' stroke-dasharray="{dash}"' if dash else ""
        out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" stroke="{st}" stroke-width="1.3"{da}/>')
    elif kind == "text":
        x, y, s, size, wt, fill, anc, halo = d
        h_ = f' paint-order="stroke" stroke="{halo}" stroke-width="4" stroke-linejoin="round"' if halo else ""
        out.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{wt}" fill="{fill}" text-anchor="{anc}"{h_}>{esc(s)}</text>')
    elif kind == "line":
        pts, st, arrow = d
        c, da, w = stroke_of(st)
        p = " ".join(f"{a},{b}" for a, b in pts)
        dd = f' stroke-dasharray="{da}"' if da else ""
        m = (' marker-end="url(#ao)"' if st == "reply" else ' marker-end="url(#ah)"') if arrow else ""
        out.append(f'<polyline points="{p}" fill="none" stroke="{c}" stroke-width="{w}"{dd}{m}/>')
    elif kind == "img":
        cx, cy, s, key = d
        out.append(f'<image x="{cx - s/2}" y="{cy - s/2}" width="{s}" height="{s}" href="data:image/svg+xml;base64,{B64[key]}"/>')
    elif kind == "badge":
        cx, cy, t = d
        out.append(f'<circle cx="{cx}" cy="{cy}" r="9.5" fill="{BLUE}" stroke="#ffffff" stroke-width="2"/>'
                   f'<text x="{cx}" y="{cy + 3.8}" font-size="{10.5 if len(t) < 2 else 9.5}" font-weight="700" fill="#ffffff" text-anchor="middle">{t}</text>')
    elif kind == "tag":
        x, y, t = d
        out.append(f'<path d="M{x},{y} h44 v12 l-8,8 h-36 z" fill="#ececec" stroke="#555555" stroke-width="1.1"/>'
                   f'<text x="{x + 8}" y="{y + 14}" font-size="11.5" font-weight="700" fill="{INK}">{t}</text>')
    elif kind == "note":
        x, y, w, h, t = d
        out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="11" fill="#e6f1fb" stroke="{BLUE}" stroke-width="1"/>'
                   f'<text x="{x + w/2}" y="{y + 15}" font-size="11" font-weight="600" fill="{BLUE}" text-anchor="middle">{esc(t)}</text>')
out.append('</svg>')
(OUT / f"{NAME}.svg").write_text("\n".join(out), encoding="utf-8")

# ---------------------------------------------------------------- draw.io
cells = ['<mxCell id="0"/>', '<mxCell id="1" parent="0"/>']
nid = [2]
def cid():
    nid[0] += 1; return f"c{nid[0]}"
def geo(x, y, w, h): return f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/>'
def vertex(val, style, x, y, w, h):
    cells.append(f'<mxCell id="{cid()}" value="{esc(val)}" style="{style}" vertex="1" parent="1">{geo(x, y, w, h)}</mxCell>')
TXT = "text;html=1;fontFamily=Segoe UI;verticalAlign=middle;spacing=0;"
for kind, layer, d in sorted(prims, key=lambda p: p[1]):
    if kind == "rect":
        x, y, w, h, fill, st, dash, rx = d
        vertex("", f"rounded=1;arcSize={max(1, rx)};fillColor={fill};strokeColor={st};{'dashed=1;' if dash else ''}", x, y, w, h)
    elif kind == "text":
        x, y, s, size, wt, fill, anc, halo = d
        w = len(s) * size * 0.56 + 8
        x0 = x - w / 2 if anc == "middle" else (x - w if anc == "end" else x)
        al = {"middle": "center", "start": "left", "end": "right"}[anc]
        vertex(s, f"{TXT}align={al};fontSize={size};fontColor={fill};{'fontStyle=1;' if wt >= 600 else ''}"
                  f"{'labelBackgroundColor=' + halo + ';' if halo else ''}", x0, y - size, w, size + 4)
    elif kind == "line":
        pts, st, arrow = d
        c, da, w = stroke_of(st)
        style = (f"html=1;rounded=0;strokeColor={c};strokeWidth={w};{'dashed=1;dashPattern=' + da + ';' if da else ''}"
                 + (("endArrow=open;endFill=0;" if st == "reply" else "endArrow=block;endFill=1;") if arrow else "endArrow=none;"))
        (sx, sy), (tx, ty) = pts[0], pts[-1]
        mids = "".join(f'<mxPoint x="{a}" y="{b}"/>' for a, b in pts[1:-1])
        arr = f'<Array as="points">{mids}</Array>' if mids else ""
        cells.append(f'<mxCell id="{cid()}" value="" style="{style}" edge="1" parent="1"><mxGeometry relative="1" as="geometry">'
                     f'<mxPoint x="{sx}" y="{sy}" as="sourcePoint"/><mxPoint x="{tx}" y="{ty}" as="targetPoint"/>{arr}</mxGeometry></mxCell>')
    elif kind == "img":
        cx, cy, s, key = d
        vertex("", f"shape=image;aspect=fixed;image=data:image/svg+xml,{B64[key]};", cx - s/2, cy - s/2, s, s)
    elif kind == "badge":
        cx, cy, t = d
        vertex(t, f"ellipse;html=1;fillColor={BLUE};strokeColor=#ffffff;strokeWidth=2;fontColor=#ffffff;fontStyle=1;fontSize=10;", cx - 10, cy - 10, 20, 20)
    elif kind == "tag":
        x, y, t = d
        vertex(t, "shape=card;flipV=1;flipH=1;size=8;fillColor=#ececec;strokeColor=#555555;fontStyle=1;fontSize=11;align=left;spacingLeft=6;", x, y, 44, 20)
    elif kind == "note":
        x, y, w, h, t = d
        vertex(t, f"rounded=1;arcSize=50;fillColor=#e6f1fb;strokeColor={BLUE};fontColor={BLUE};fontStyle=1;fontSize=11;", x, y, w, h)

drawio = ('<mxfile host="app.diagrams.net"><diagram id="pulsehealth-seq" name="Alert sequence">'
          f'<mxGraphModel dx="{W}" dy="{H}" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="{W}" pageHeight="{H}" math="0" shadow="0">'
          f'<root>{"".join(cells)}</root></mxGraphModel></diagram></mxfile>')
(OUT / f"{NAME}.drawio").write_text(drawio, encoding="utf-8")
print("ok", n, "steps", W, "x", H)
