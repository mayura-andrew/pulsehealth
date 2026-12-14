#!/usr/bin/env python3
"""PulseHealth Azure architecture: one layout spec -> SVG (for PNG/report) + draw.io (editable).

Usage: python3 -I build.py <icons_dir> <out_dir>
"""
import base64, html, sys, pathlib

ICONS = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2]); OUT.mkdir(parents=True, exist_ok=True)

W, H = 1720, 1340
FONT = "Segoe UI, Open Sans, Noto Sans, Arial, sans-serif"
BLUE = "#0078D4"; INK = "#1b1b1b"; MUT = "#5c5c5c"; LINE = "#3c3c3c"

ICON = {
    "devices":  "intune/10332-icon-service-Devices.svg",
    "users":    "identity/10230-icon-service-Users.svg",
    "entra":    "identity/10232-icon-service-App-Registrations.svg",
    "eh":       "analytics/00039-icon-service-Event-Hubs.svg",
    "sb":       "integration/10836-icon-service-Azure-Service-Bus.svg",
    "app":      "other/02884-icon-service-Worker-Container-App.svg",
    "cae":      "other/02989-icon-service-Container-Apps-Environments.svg",
    "redis":    "databases/10137-icon-service-Cache-Redis.svg",
    "cosmos":   "databases/10121-icon-service-Azure-Cosmos-DB.svg",
    "storage":  "storage/10086-icon-service-Storage-Accounts.svg",
    "kv":       "security/10245-icon-service-Key-Vaults.svg",
    "pe":       "other/02579-icon-service-Private-Endpoints.svg",
    "vnet":     "networking/10061-icon-service-Virtual-Networks.svg",
    "subnet":   "networking/02742-icon-service-Subnet.svg",
    "acr":      "containers/10105-icon-service-Container-Registries.svg",
    "mi":       "identity/10227-icon-service-Managed-Identities.svg",
    "appi":     "monitor/00012-icon-service-Application-Insights.svg",
    "law":      "monitor/00009-icon-service-Log-Analytics-Workspaces.svg",
    "alerts":   "management + governance/00002-icon-service-Alerts.svg",
    "budget":   "general/10793-icon-service-Cost-Budgets.svg",
    "policy":   "management + governance/10316-icon-service-Policy.svg",
    "sub":      "general/10002-icon-service-Subscriptions.svg",
    "rg":       "general/10007-icon-service-Resource-Groups.svg",
}
B64 = {k: base64.b64encode((ICONS / v).read_bytes()).decode() for k, v in ICON.items()}

# ---------------------------------------------------------------- layout spec
# groups: (x, y, w, h, title, style, icon)   style: sub | region | standby | vnet | subnet | cae | zone | band
groups = [
    (20, 40, 200, 700, "Hospital ward", "zone", None),
    (240, 20, 1460, 975, "Azure subscription", "sub", "sub"),
    (258, 50, 1090, 930, "Central India · primary · rg-pulse-prod-ci", "region", "rg"),
    (1366, 50, 318, 930, "South India · warm standby · rg-pulse-prod-si", "standby", "rg"),
    (450, 200, 560, 600, "VNet · vnet-pulse-prod-ci", "vnet", "vnet"),
    (470, 238, 520, 392, "snet-apps /23 · delegated to Container Apps", "subnet", "subnet"),
    (488, 272, 484, 345, "Container Apps environment · Consumption", "cae", "cae"),
    (470, 650, 520, 135, "snet-endpoints /24 · private endpoints", "subnet", "subnet"),
    (1075, 200, 255, 600, "Data · private access only", "zone", None),
    (276, 828, 1054, 140, "Shared platform", "zone", None),
    (240, 1010, 1460, 125, "Delivery · GitHub", "band", None),
]

# nodes: key -> (cx, cy, size, icon, [label lines])
nodes = {
    "gw":   (120, 330, 56, "devices", ["Bedside monitors", "and gateways"]),
    "nurse":(120, 560, 56, "users", ["Nurses", "ward dashboard"]),
    "entra":(120, 860, 52, "entra", ["Microsoft Entra ID", "sign-in · OIDC"]),
    "eh":   (355, 330, 56, "eh", ["Event Hubs", "telemetry · 16 partitions", "cg processor · archiver"]),
    "sb":   (740, 128, 52, "sb", ["Service Bus", "topic alerts · queue invalid"]),
    "proc": (580, 330, 52, "app", ["vitals-processor", "NEWS2 · 1–16 replicas"]),
    "alert":(880, 330, 52, "app", ["alert-service", "dashboard · blue/green"]),
    "arch": (580, 505, 52, "app", ["audit-archiver", "raw → Blob"]),
    "sim":  (730, 505, 52, "app", ["device-simulator", "demo load"]),
    "pat":  (880, 505, 52, "app", ["patient-service", "bed ↔ device API"]),
    "pe1":  (540, 706, 34, "pe", ["Event Hubs"]),
    "pe2":  (640, 706, 34, "pe", ["Redis"]),
    "pe3":  (740, 706, 34, "pe", ["Cosmos DB"]),
    "pe4":  (840, 706, 34, "pe", ["Blob"]),
    "pe5":  (940, 706, 34, "pe", ["Key Vault"]),
    "redis":(1202, 300, 52, "redis", ["Azure Managed Redis", "board · dedupe · hot state"]),
    "cosmos":(1202, 430, 52, "cosmos", ["Cosmos DB (NoSQL)", "alerts · 1-min vitals"]),
    "blob": (1202, 572, 52, "storage", ["Storage account", "raw + audit · WORM 7 y"]),
    "kv":   (1202, 712, 48, "kv", ["Key Vault", "CMK for storage"]),
    "acr":  (330, 885, 44, "acr", ["Container Registry"]),
    "mi":   (460, 885, 44, "mi", ["Managed identities", "one per app"]),
    "appi": (590, 885, 44, "appi", ["Application Insights"]),
    "law":  (760, 885, 44, "law", ["Log Analytics", "1 GB/day cap"]),
    "mon":  (890, 885, 44, "alerts", ["Monitor alerts", "5 rules → email"]),
    "bud":  (1020, 885, 44, "budget", ["Cost budget"]),
    "pol":  (1150, 885, 44, "policy", ["Azure Policy", "cost-tag audit"]),
    "eh2":  (1525, 330, 52, "eh", ["Event Hubs", "Geo-DR secondary"]),
    "cae2": (1525, 505, 52, "cae", ["Container Apps", "same 5 apps", "processor min 1"]),
    "r2":   (1455, 690, 40, "redis", ["Redis"]),
    "s2":   (1525, 690, 40, "sb", ["Service Bus"]),
    "b2":   (1595, 690, 40, "storage", ["Storage"]),
}

# edges: (points, style, label, label_xy, step, step_xy, both_ends)
# style: data | async | ctrl
edges = [
    ([(148, 330), (325, 330)], "data", "AMQP via alias", (236, 320), "1", (236, 345), False),
    ([(383, 330), (552, 330)], "data", None, None, "2", (468, 330), False),
    ([(580, 302), (580, 128), (712, 128)], "data", None, None, "4", (580, 168), False),
    ([(768, 128), (880, 128), (880, 302)], "data", None, None, "5", (880, 168), False),
    ([(608, 318), (770, 318), (770, 254), (1202, 254), (1202, 272)], "data", "dedupe · latest vitals", (1080, 247), "3", (960, 254), False),
    ([(908, 312), (1174, 312)], "data", "board + pub/sub", (1040, 305), "6", (950, 312), False),
    ([(908, 330), (1050, 330), (1050, 430), (1174, 430)], "data", "alert history", (1112, 423), None, None, False),
    ([(908, 346), (1035, 346), (1035, 562), (1174, 562)], "async", "audit 60 s", (1112, 555), None, None, False),
    ([(383, 345), (505, 345), (505, 505), (552, 505)], "data", None, None, "8", (505, 430), False),
    ([(608, 505), (650, 505), (650, 596), (1174, 596)], "async", "gzip NDJSON, then checkpoint", (800, 589), None, None, False),
    ([(852, 342), (820, 342), (820, 455), (425, 455), (425, 560), (150, 560)], "data", "HTTPS · SSE · acknowledge", (290, 550), "7", (620, 455), True),
    ([(120, 625), (120, 830)], "ctrl", "sign-in", (152, 710), None, None, False),
    ([(990, 717), (1075, 717)], "ctrl", "Private Link", (1032, 708), None, None, False),
    ([(1228, 712), (1300, 712), (1300, 572), (1230, 572)], "ctrl", "CMK", (1300, 645), None, None, False),
    ([(590, 619), (590, 860)], "async", "telemetry", (556, 815), "9", (590, 812), False),
    ([(614, 885), (736, 885)], "async", None, None, None, None, False),
    ([(784, 885), (866, 885)], "async", None, None, None, None, False),
    ([(330, 862), (330, 600), (486, 600)], "ctrl", "AcrPull", (368, 593), None, None, False),
    ([(355, 302), (355, 92), (1525, 92), (1525, 302)], "ctrl", "Geo-DR alias evh-pulse-alias · failover re-points it", (1100, 85), None, None, True),
    ([(1497, 505), (1420, 505), (1420, 440), (1230, 440)], "ctrl", "uses primary Cosmos", (1430, 432), None, None, False),
    # delivery
    ([(240, 1085), (120, 1085), (120, 926)], "ctrl", "OIDC, no secrets", (180, 1075), "A", (180, 1085), False),
    ([(330, 1010), (330, 930)], "data", "push · tag = SHA", (390, 990), "B", (330, 968), False),
    ([(690, 1010), (690, 619)], "data", "deploy revision", (735, 990), "C", (690, 960), False),
    ([(1240, 1010), (1240, 997)], "ctrl", None, None, "D", (1240, 1003), False),
]

pills = [  # delivery band chips: (x, y, w, text)
    (262, 1078, 300, "app-ci: test → Sonar → Dependency-Check"),
    (572, 1078, 270, "→ build → Trivy → push → deploy"),
    (852, 1078, 180, "nightly CVE scan"),
    (1042, 1078, 300, "infra: OpenTofu plan / apply"),
    (1352, 1078, 140, "teardown"),
    (1502, 1078, 170, "dependabot"),
]

legend_flow = [
    "1  Monitors send vitals over AMQP to Event Hubs, through the Geo-DR alias",
    "2  vitals-processor pulls (consumer group processor), validates and scores NEWS2",
    "3  Dedupe check and latest vitals in Redis; 1-min aggregates go to Cosmos DB",
    "4  An alert goes to the Service Bus topic before any slow write",
    "5  alert-service receives it (subscription dashboard, peek-lock)",
    "6  Shared board in Redis, history in Cosmos DB, audit batch to Blob (WORM)",
    "7  Nurses sign in with Entra ID; live dashboard over SSE; acknowledge",
    "8  audit-archiver pulls (consumer group archiver) and archives raw readings",
    "9  All apps send telemetry to Application Insights; alert rules email the team",
]
legend_cicd = [
    "A  GitHub Actions signs in to Azure with OIDC: no stored secret",
    "B  Images pushed to Container Registry after the Trivy scan",
    "C  Rolling update for consumers, blue/green for alert-service",
    "D  OpenTofu provisions both regions from the same modules",
]

GSTYLE = {  # fill, stroke, dash, title colour
    "sub":     ("#ffffff", "#0078D4", "", BLUE),
    "region":  ("#f7fbff", "#7fb2e5", "", INK),
    "standby": ("#fafafa", "#9a9a9a", "8 5", INK),
    "vnet":    ("#eef6ee", "#55a046", "", INK),
    "subnet":  ("#ffffff", "#8cc084", "5 4", INK),
    "cae":     ("#f3f2fb", "#8378de", "", INK),
    "zone":    ("#ffffff", "#b8b8b8", "", INK),
    "band":    ("#f6f6f6", "#9a9a9a", "", INK),
}
ESTYLE = {"data": (LINE, "", 1.6), "async": (LINE, "6 4", 1.4), "ctrl": ("#6b6b6b", "2 3", 1.3)}

# ---------------------------------------------------------------- SVG
def esc(s): return html.escape(s, quote=True)

def svg_text(x, y, s, size=12, weight=400, fill=INK, anchor="middle"):
    return f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill}" text-anchor="{anchor}">{esc(s)}</text>'

def img(cx, cy, size, key):
    x, y = cx - size / 2, cy - size / 2
    return f'<image x="{x}" y="{y}" width="{size}" height="{size}" href="data:image/svg+xml;base64,{B64[key]}"/>'

out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}">',
       '<defs>'
       f'<marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{LINE}"/></marker>'
       '</defs>',
       f'<rect width="{W}" height="{H}" fill="#ffffff"/>']

titles = []
for (x, y, w, h, title, st, ic) in groups:
    fill, stroke, dash, tc = GSTYLE[st]
    d = f' stroke-dasharray="{dash}"' if dash else ""
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{fill}" stroke="{stroke}" stroke-width="1.4"{d}/>')
    halo = f'paint-order="stroke" stroke="{fill}" stroke-width="6" stroke-linejoin="round"'
    if title.startswith(("snet-endpoints", "Shared platform")):
        titles.append(svg_text(x + w - 12, y + 22, title, 12.5, 600, tc, "end").replace("<text ", f"<text {halo} "))
        continue
    tx = x + 10
    if ic:
        titles.append(f'<rect x="{x + 8}" y="{y + 6}" width="22" height="22" fill="{fill}"/>' + img(x + 19, y + 17, 18, ic)); tx = x + 34
    titles.append(svg_text(tx, y + 22, title, 12.5, 600, tc, "start").replace("<text ", f"<text {halo} "))

def edge_svg(pts, st, both):
    col, dash, wdt = ESTYLE[st]
    d = f' stroke-dasharray="{dash}"' if dash else ""
    p = " ".join(f"{a},{b}" for a, b in pts)
    ms = ' marker-start="url(#ah)"' if both else ""
    return f'<polyline points="{p}" fill="none" stroke="{col}" stroke-width="{wdt}"{d} marker-end="url(#ah)"{ms}/>'

for (pts, st, lab, lxy, step, sxy, both) in edges:
    out.append(edge_svg(pts, st, both))
out.extend(titles)
for (pts, st, lab, lxy, step, sxy, both) in edges:
    if lab:
        out.append(f'<text x="{lxy[0]}" y="{lxy[1]}" font-size="11" fill="{MUT}" text-anchor="middle" '
                   f'paint-order="stroke" stroke="#ffffff" stroke-width="4" stroke-linejoin="round">{esc(lab)}</text>')

for k, (cx, cy, s, ic, lines) in nodes.items():
    out.append(img(cx, cy, s, ic))
    y = cy + s / 2 + 15
    for i, ln in enumerate(lines):
        out.append(f'<text x="{cx}" y="{y + i*14}" font-size="{12 if i == 0 else 10.5}" font-weight="{600 if i == 0 else 400}" '
                   f'fill="{INK if i == 0 else MUT}" text-anchor="middle" paint-order="stroke" stroke="#ffffff" stroke-width="3">{esc(ln)}</text>')

def badge(cx, cy, t):
    return (f'<circle cx="{cx}" cy="{cy}" r="10" fill="{BLUE}" stroke="#ffffff" stroke-width="2"/>'
            + svg_text(cx, cy + 4, t, 11.5, 700, "#ffffff"))

for (pts, st, lab, lxy, step, sxy, both) in edges:
    if step:
        out.append(badge(*sxy, step))

for (x, y, w, t) in pills:
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="30" rx="15" fill="#ffffff" stroke="#9a9a9a"/>')
    out.append(svg_text(x + w / 2, y + 19.5, t, 12, 400, INK))
out.append(svg_text(262, 1062, "Seven-gate app pipeline, infrastructure pipeline and scheduled jobs (GitHub Actions)", 11, 400, MUT, "start"))

# legend
LY = 1190
out.append(svg_text(20, LY, "Data flow", 13, 700, INK, "start"))
for i, t in enumerate(legend_flow):
    n, rest = t.split("  ", 1)
    yy = LY + 22 + i * 15.5
    out.append(f'<circle cx="28" cy="{yy - 4}" r="7.5" fill="{BLUE}"/>' + svg_text(28, yy - 0.5, n, 9.5, 700, "#ffffff"))
    out.append(svg_text(42, yy, rest, 11.5, 400, INK, "start"))
LX = 700
out.append(svg_text(LX, LY, "Delivery", 13, 700, INK, "start"))
for i, t in enumerate(legend_cicd):
    n, rest = t.split("  ", 1)
    yy = LY + 22 + i * 15.5
    out.append(f'<circle cx="{LX + 8}" cy="{yy - 4}" r="7.5" fill="{BLUE}"/>' + svg_text(LX + 8, yy - 0.5, n, 9.5, 700, "#ffffff"))
    out.append(svg_text(LX + 22, yy, rest, 11.5, 400, INK, "start"))
KX = 1250
out.append(svg_text(KX, LY, "Lines", 13, 700, INK, "start"))
for i, (st, t) in enumerate([("data", "Request or data path"), ("async", "Background or batch write"), ("ctrl", "Identity, network or control plane")]):
    yy = LY + 22 + i * 18
    out.append(edge_svg([(KX, yy - 4), (KX + 46, yy - 4)], st, False))
    out.append(svg_text(KX + 56, yy, t, 11.5, 400, INK, "start"))
out.append(svg_text(KX, LY + 92, "Icons: Microsoft Azure Architecture Icons", 10.5, 400, MUT, "start"))
out.append('</svg>')
(OUT / "pulsehealth-azure-architecture.svg").write_text("\n".join(out), encoding="utf-8")

# ---------------------------------------------------------------- draw.io
cells = ['<mxCell id="0"/>', '<mxCell id="1" parent="0"/>']
nid = [2]
def cid():
    nid[0] += 1; return f"c{nid[0]}"

def geo(x, y, w, h): return f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/>'

for (x, y, w, h, title, st, ic) in groups:
    fill, stroke, dash, tc = GSTYLE[st]
    style = (f"rounded=1;arcSize=1;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
             f"{'dashed=1;dashPattern=' + dash.replace(' ', ' ') + ';' if dash else ''}"
             f"verticalAlign=top;align={'right' if title.startswith(("snet-endpoints", "Shared platform")) else 'left'};spacingRight=10;spacingLeft={30 if ic and not title.startswith("snet-endpoints") else 8};spacingTop=4;fontStyle=1;fontSize=12;fontColor={tc};fontFamily=Segoe UI;")
    cells.append(f'<mxCell id="{cid()}" value="{esc(title)}" style="{style}" vertex="1" parent="1">{geo(x, y, w, h)}</mxCell>')
    if ic and not title.startswith("snet-endpoints"):
        cells.append(f'<mxCell id="{cid()}" value="" style="shape=image;aspect=fixed;image=data:image/svg+xml,{B64[ic]};" vertex="1" parent="1">{geo(x + 10, y + 8, 18, 18)}</mxCell>')

for k, (cx, cy, s, ic, lines) in nodes.items():
    label = "<b>" + esc(lines[0]) + "</b>" + "".join("<br><font style=&quot;font-size:10px&quot; color=&quot;#5c5c5c&quot;>" + esc(l) + "</font>" for l in lines[1:])
    style = (f"shape=image;aspect=fixed;html=1;image=data:image/svg+xml,{B64[ic]};verticalLabelPosition=bottom;"
             "verticalAlign=top;labelBackgroundColor=#ffffff;fontSize=12;fontFamily=Segoe UI;")
    cells.append(f'<mxCell id="{cid()}" value="{esc(label)}" style="{style}" vertex="1" parent="1">{geo(cx - s/2, cy - s/2, s, s)}</mxCell>')

for (pts, st, lab, lxy, step, sxy, both) in edges:
    col, dash, wdt = ESTYLE[st]
    style = (f"endArrow=block;endFill=1;html=1;rounded=0;strokeColor={col};strokeWidth={wdt};fontSize=11;fontColor=#5c5c5c;"
             f"labelBackgroundColor=#ffffff;{'dashed=1;dashPattern=' + dash + ';' if dash else ''}"
             f"{'startArrow=block;startFill=1;' if both else ''}")
    (sx, sy), (tx, ty) = pts[0], pts[-1]
    mids = "".join(f'<mxPoint x="{a}" y="{b}"/>' for a, b in pts[1:-1])
    arr = f'<Array as="points">{mids}</Array>' if mids else ""
    cells.append(f'<mxCell id="{cid()}" value="" style="{style}" edge="1" parent="1"><mxGeometry relative="1" as="geometry">'
                 f'<mxPoint x="{sx}" y="{sy}" as="sourcePoint"/><mxPoint x="{tx}" y="{ty}" as="targetPoint"/>{arr}</mxGeometry></mxCell>')
    if lab:
        cells.append(f'<mxCell id="{cid()}" value="{esc(lab)}" style="text;html=1;align=center;verticalAlign=middle;fontSize=11;fontColor=#5c5c5c;labelBackgroundColor=#ffffff;fontFamily=Segoe UI;" vertex="1" parent="1">{geo(lxy[0]-90, lxy[1]-14, 180, 18)}</mxCell>')
    if step:
        cells.append(f'<mxCell id="{cid()}" value="{step}" style="ellipse;whiteSpace=wrap;html=1;fillColor={BLUE};strokeColor=#ffffff;strokeWidth=2;fontColor=#ffffff;fontStyle=1;fontSize=11;" vertex="1" parent="1">{geo(sxy[0]-10, sxy[1]-10, 20, 20)}</mxCell>')

for (x, y, w, t) in pills:
    cells.append(f'<mxCell id="{cid()}" value="{esc(t)}" style="rounded=1;arcSize=50;whiteSpace=wrap;html=1;fillColor=#ffffff;strokeColor=#9a9a9a;fontSize=12;fontFamily=Segoe UI;" vertex="1" parent="1">{geo(x, y, w, 30)}</mxCell>')

leg = "<b>Data flow</b><br>" + "<br>".join(esc(t) for t in legend_flow)
cells.append(f'<mxCell id="{cid()}" value="{esc(leg)}" style="text;html=1;align=left;verticalAlign=top;fontSize=12;fontFamily=Segoe UI;" vertex="1" parent="1">{geo(20, LY - 16, 660, 170)}</mxCell>')
leg2 = "<b>Delivery</b><br>" + "<br>".join(esc(t) for t in legend_cicd)
cells.append(f'<mxCell id="{cid()}" value="{esc(leg2)}" style="text;html=1;align=left;verticalAlign=top;fontSize=12;fontFamily=Segoe UI;" vertex="1" parent="1">{geo(LX, LY - 16, 520, 100)}</mxCell>')

drawio = ('<mxfile host="app.diagrams.net"><diagram id="pulsehealth" name="PulseHealth on Azure">'
          f'<mxGraphModel dx="{W}" dy="{H}" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="{W}" pageHeight="{H}" math="0" shadow="0">'
          f'<root>{"".join(cells)}</root></mxGraphModel></diagram></mxfile>')
(OUT / "pulsehealth-azure-architecture.drawio").write_text(drawio, encoding="utf-8")
print("ok", len(nodes), "nodes", len(edges), "edges")
