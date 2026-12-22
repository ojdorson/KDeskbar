import os, sys
out = sys.argv[1]
head = '''<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><defs>
<linearGradient id="body" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f2f2f2"/><stop offset="1" stop-color="#9c9c9c"/></linearGradient>
<linearGradient id="cone" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#7d7d7d"/><stop offset="1" stop-color="#d8d8d8"/></linearGradient>
<linearGradient id="wave" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe066"/><stop offset="1" stop-color="#ff9a00"/></linearGradient>
</defs>
<ellipse cx="30" cy="57" rx="20" ry="3" fill="#000" opacity="0.18"/>
<path d="M6 23 H20 V41 H6 Z" fill="url(#body)" stroke="#333333" stroke-width="2" stroke-linejoin="round"/>
<path d="M20 23 L35 10 V54 L20 41 Z" fill="url(#cone)" stroke="#333333" stroke-width="2" stroke-linejoin="round"/>
<path d="M9 26 H17" stroke="#ffffff" stroke-width="1.4" opacity="0.8"/>
'''
waves = [
 'M41 24 A11 11 0 0 1 41 40',
 'M46 17 A19 19 0 0 1 46 47',
 'M51 10 A27 27 0 0 1 51 54',
]
def wave(d):
    # dark outline under a bright orange stroke, Haiku-style
    return (f'<path d="{d}" fill="none" stroke="#333333" stroke-width="7" stroke-linecap="round"/>'
            f'<path d="{d}" fill="none" stroke="url(#wave)" stroke-width="4" stroke-linecap="round"/>')
mute = ('<path d="M42 23 L58 41 M58 23 L42 41" stroke="#333333" stroke-width="8" stroke-linecap="round"/>'
        '<path d="M42 23 L58 41 M58 23 L42 41" stroke="#e02424" stroke-width="5" stroke-linecap="round"/>')
icons = {
 "audio-volume-muted": mute,
 "audio-volume-low": wave(waves[0]),
 "audio-volume-medium": wave(waves[0]) + wave(waves[1]),
 "audio-volume-high": wave(waves[0]) + wave(waves[1]) + wave(waves[2]),
}
os.makedirs(out, exist_ok=True)
for name, extra in icons.items():
    open(f"{out}/{name}.svg", "w").write(head + extra + "</svg>\n")
    for alias in (f"{name}-symbolic",):
        p = f"{out}/{alias}.svg"
        if os.path.lexists(p): os.remove(p)
        os.symlink(f"{name}.svg", p)
# names some apps use for the high/max and mute states
for alias, target in (("audio-volume-high-danger", "audio-volume-high"), ("audio-volume-overamplified", "audio-volume-high"), ("audio-volume-off", "audio-volume-muted")):
    for suf in ("", "-symbolic"):
        p = f"{out}/{alias}{suf}.svg"
        if os.path.lexists(p): os.remove(p)
        os.symlink(f"{target}.svg", p)
print("ok")
