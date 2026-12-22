import os, sys
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
written = []

DEFS = '''<defs>
<linearGradient id="grey" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f2f2f2"/><stop offset="1" stop-color="#9c9c9c"/></linearGradient>
<linearGradient id="warm" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe066"/><stop offset="1" stop-color="#ff9a00"/></linearGradient>
<linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe58a"/><stop offset="1" stop-color="#d99a1c"/></linearGradient>
<linearGradient id="blue" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7fb2ff"/><stop offset="1" stop-color="#2f5fc0"/></linearGradient>
<linearGradient id="green" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8fe08f"/><stop offset="1" stop-color="#2e8f2e"/></linearGradient>
<linearGradient id="amber" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffd27a"/><stop offset="1" stop-color="#e07a00"/></linearGradient>
<linearGradient id="redg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff8a7a"/><stop offset="1" stop-color="#c41e1e"/></linearGradient>
<linearGradient id="board" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#e2b46c"/><stop offset="1" stop-color="#9c6a2c"/></linearGradient>
</defs>'''
SHADOW = '<ellipse cx="32" cy="58" rx="20" ry="3" fill="#000" opacity="0.18"/>'
O = 'stroke="#333333" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"'

def svg(body, shadow=True):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
            + DEFS + (SHADOW if shadow else '') + body + '</svg>\n')

def stroke2(d, fill_stroke, w=4, ow=7):
    """Haiku-style line: dark outline under a coloured stroke."""
    return (f'<path d="{d}" fill="none" stroke="#333333" stroke-width="{ow}" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<path d="{d}" fill="none" stroke="{fill_stroke}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>')

RED_X = stroke2("M44 40 L58 54 M58 40 L44 54", "#e02424", 4.5, 8)
RED_SLASH = stroke2("M12 12 L52 52", "#e02424", 4.5, 8)

def save(name, content, aliases=()):
    p = f"{out}/{name}.svg"
    if os.path.lexists(p): os.remove(p)
    open(p, "w").write(content)
    written.append(name)
    for a in list(aliases) + [name + "-symbolic"]:
        q = f"{out}/{a}.svg"
        if os.path.lexists(q): os.remove(q)
        os.symlink(f"{name}.svg", q)

# ---------------------------------------------------------------- notifications
BELL = (f'<path d="M32 8 C21 8 17 17 17 27 V37 L11 45 H53 L47 37 V27 C47 17 43 8 32 8 Z" fill="url(#gold)" {O}/>'
        f'<path d="M22 24 C22 18 25 14 30 13" fill="none" stroke="#fff6cc" stroke-width="2" stroke-linecap="round" opacity="0.9"/>'
        f'<path d="M26 47 A6 6 0 0 0 38 47" fill="url(#grey)" {O}/>')
BADGE = f'<circle cx="48" cy="15" r="8" fill="url(#redg)" {O}/><circle cx="46" cy="12.5" r="2.2" fill="#ffffff" opacity="0.7"/>'
save("notification-inactive", svg(BELL), ["notification-empty", "notification-progress-inactive", "notifications"])
save("notification-active", svg(BELL + BADGE), ["notification-new", "notification-progress-active"])
save("notification-disabled", svg(BELL + RED_SLASH), ["notifications-disabled"])

# ---------------------------------------------------------------- clipboard
CLIP = (f'<rect x="13" y="10" width="38" height="46" rx="3" fill="url(#board)" {O}/>'
        f'<rect x="18" y="17" width="28" height="34" fill="#ffffff" stroke="#555555" stroke-width="1.4"/>'
        '<path d="M22 25 H42 M22 31 H42 M22 37 H38 M22 43 H40" stroke="#8a8a8a" stroke-width="2" stroke-linecap="round"/>'
        f'<rect x="23" y="6" width="18" height="9" rx="2" fill="url(#grey)" {O}/>')
save("klipper", svg(CLIP))

# ---------------------------------------------------------------- bluetooth
def bt(fill, extra=""):
    badge = f'<path d="M32 5 C46 5 52 14 52 32 C52 50 46 59 32 59 C18 59 12 50 12 32 C12 14 18 5 32 5 Z" fill="{fill}" {O}/>'
    rune = '<path d="M24 22 L40 40 L32 48 V16 L40 24 L24 42" fill="none" stroke="#ffffff" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>'
    return svg(badge + rune + extra, shadow=False)
save("network-bluetooth-activated", bt("url(#blue)"),
     ["network-bluetooth", "network-bluetooth-activated-locked", "preferences-system-bluetooth",
      "preferences-system-bluetooth-activated", "preferences-system-bluetooth-battery", "network-wireless-bluetooth"])
save("network-bluetooth-inactive", bt("url(#grey)"), ["preferences-system-bluetooth-inactive"])

# ---------------------------------------------------------------- brightness / night light
def sun(r_core=11, ray=(17, 26), extra=""):
    import math
    rays = ""
    for i in range(8):
        a = i * math.pi / 4
        x1, y1 = 32 + ray[0] * math.cos(a), 32 + ray[0] * math.sin(a)
        x2, y2 = 32 + ray[1] * math.cos(a), 32 + ray[1] * math.sin(a)
        rays += stroke2(f"M{x1:.1f} {y1:.1f} L{x2:.1f} {y2:.1f}", "url(#warm)", 4, 7)
    return rays + f'<circle cx="32" cy="32" r="{r_core}" fill="url(#warm)" {O}/>' + extra
MOON = lambda fill: f'<path d="M40 8 A24 24 0 1 0 56 40 A18 18 0 1 1 40 8 Z" fill="{fill}" {O}/>'
save("brightness-high", svg(sun()))
save("brightness-low", svg(sun(9, (15, 20))))
save("redshift-status-day", svg(sun()))
save("redshift-status-on", svg(MOON("url(#gold)")))
save("redshift-status-off", svg(MOON("url(#grey)")))

# ---------------------------------------------------------------- wi-fi
ARCS = ["M22 40 A14 14 0 0 1 42 40", "M14 32 A25 25 0 0 1 50 32", "M6 24 A36 36 0 0 1 58 24"]
def wifi(lit, extra="", off=False):
    """lit = 0..4 : dot, then arcs from inside out"""
    body = ""
    for i, d in enumerate(ARCS):
        on = (lit >= i + 2) and not off
        body += stroke2(d, "url(#warm)" if on else "#c8c8c8", 5, 9)
    dot_on = lit >= 1 and not off
    body += f'<circle cx="32" cy="49" r="5.5" fill="{"url(#warm)" if dot_on else "#c8c8c8"}" {O}/>'
    return svg(body + extra)
LOCK = (f'<path d="M47 45 V41 A5 5 0 0 1 57 41 V45" fill="none" stroke="#333333" stroke-width="2.5"/>'
        f'<rect x="44" y="45" width="16" height="12" rx="2" fill="url(#gold)" {O}/>')
WARN = (f'<path d="M51 38 L61 57 H41 Z" fill="url(#gold)" {O}/>'
        '<path d="M51 44 V50 M51 53.5 V54" stroke="#333333" stroke-width="2.5" stroke-linecap="round"/>')
levels = {0: 0, 20: 1, 40: 2, 60: 3, 80: 3, 100: 4}
for pct, lit in levels.items():
    save(f"network-wireless-{pct}", wifi(lit))
    save(f"network-wireless-{pct}-locked", wifi(lit, LOCK))
    save(f"network-wireless-{pct}-limited", wifi(lit, WARN))
for pct, lit in {"00": 0, "20": 1, "25": 1, "40": 2, "50": 2, "60": 3, "75": 3, "80": 3, "100": 4}.items():
    save(f"network-wireless-connected-{pct}", wifi(lit))
for nm, lit in {"none": 0, "weak": 1, "ok": 2, "good": 3, "excellent": 4}.items():
    save(f"network-wireless-signal-{nm}", wifi(lit))
save("network-wireless", wifi(4), ["network-wireless-on", "network-wireless-available", "network-wireless-hotspot"])
save("network-wireless-acquiring", wifi(2))
save("network-wireless-disconnected", wifi(0, RED_X, off=True),
     ["network-wireless-off", "network-offline", "network-disconnect"])
save("network-limited", wifi(4, WARN))

# ---------------------------------------------------------------- battery
BOLT = (f'<path d="M35 14 L22 35 H31 L27 52 L42 29 H33 L37 14 Z" fill="url(#warm)" stroke="#333333" stroke-width="2" stroke-linejoin="round"/>')
def battery(pct, charging=False, missing=False):
    body = f'<rect x="6" y="18" width="46" height="28" rx="4" fill="url(#grey)" {O}/>'
    body += f'<rect x="52" y="25" width="6" height="14" rx="1.5" fill="url(#grey)" {O}/>'
    body += '<rect x="10" y="22" width="38" height="20" rx="2" fill="#5a5a5a"/>'
    if not missing and pct > 0:
        w = max(3, round(38 * pct / 100))
        g = "url(#green)" if pct > 30 else ("url(#amber)" if pct > 10 else "url(#redg)")
        body += f'<rect x="10" y="22" width="{w}" height="20" rx="2" fill="{g}"/>'
        body += f'<rect x="11" y="23" width="{max(1, w-2)}" height="4" rx="1" fill="#ffffff" opacity="0.45"/>'
    if charging:
        body += BOLT
    if missing:
        body += RED_X
    return svg(body)
for pct in range(0, 101, 10):
    n = f"battery-{pct:03d}"
    profiles = [f"{n}-profile-{p}" for p in ("balanced", "performance", "powersave")]
    save(n, battery(pct), profiles)
    cprof = [f"{n}-charging-profile-{p}" for p in ("balanced", "performance", "powersave")]
    save(f"{n}-charging", battery(pct, charging=True), cprof)
for nm, pct in {"full": 100, "good": 70, "low": 25, "caution": 10, "empty": 0}.items():
    save(f"battery-{nm}", battery(pct))
    save(f"battery-{nm}-charging", battery(pct, charging=True))
save("battery-missing", battery(0, missing=True))
print(len(written), "icons drawn")
