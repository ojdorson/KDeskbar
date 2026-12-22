#!/usr/bin/env python3
"""Build the FEDORA leaf-menu button for the Haiku Deskbar.

Thin geometric FEDORA letters in Haiku-logo style, using the three leaves from
Haiku's wordmark (art/haiku-logo-white.svg): green = E's middle arm,
yellow = inside the O, orange = A's crossbar. Drawn on a bevelled grey
Haiku button sized for a 198 px wide Deskbar.

usage: mklogo.py haiku-logo-white.svg out.svg
"""
import re, sys

src, out = sys.argv[1], sys.argv[2]
s = open(src).read()
grads = {m.group(1): m.group(0) for m in re.finditer(r'<radialGradient id="(gradient\d+)".*?</radialGradient>', s, re.S)}
leaf = {g: d for g, d in re.findall(r'<path style="fill:url\(#(gradient\d+)\)"\s+d="([^"]*)"\s*/>', s)}
# gradient0 = yellow leaf (bbox x508-587 y58-145), gradient1 = orange (A crossbar), gradient2 = green (x3-140 y67-117)

ink = "#3a3a3a"
letters = f'''<g fill="none" stroke="{ink}" stroke-width="14" stroke-linecap="butt" stroke-linejoin="miter">
  <path d="M47 33 V140 M40 40 H105 M40 86.5 H95"/>
  <path d="M157 33 V140 M150 40 H210 M150 133 H210"/>
  <g transform="translate(20 0)">
  <path d="M242 33 V140 M235 40 H262 A46.5 46.5 0 0 1 262 133 H235"/>
  <ellipse cx="385" cy="86.5" rx="46" ry="46.5"/>
  <path d="M472 33 V140 M465 40 H500 A23.25 23.25 0 0 1 500 86.5 H465 M492 86.5 L530 140"/>
  <path d="M548 140 L593 36 L638 140"/>
  </g>
 </g>'''
leaves = f'''{grads["gradient0"]}{grads["gradient1"]}{grads["gradient2"]}
 <g transform="translate(146 80) scale(0.66) translate(-4 -92)"><path fill="url(#gradient2)" d="{leaf["gradient2"]}"/></g>
 <g transform="translate(403.5 0)"><path fill="url(#gradient1)" d="{leaf["gradient1"]}"/></g>
 <g transform="translate(405 86.5) scale(0.9) translate(-548 -101)"><path fill="url(#gradient0)" d="{leaf["gradient0"]}"/></g>'''

LX0, LY0, LW, LH = 36, 25, 670, 125          # logo content box (logo units)
W, H = 198, 46                               # button size (px)
sc = (W - 12) / LW
tx, ty = (W - LW*sc)/2 - LX0*sc, (H - LH*sc)/2 - LY0*sc
svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
 <defs><linearGradient id="btn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#efefef"/><stop offset="1" stop-color="#d2d2d2"/></linearGradient></defs>
 <rect x="0.5" y="0.5" width="{W-1}" height="{H-1}" fill="url(#btn)" stroke="#707070"/>
 <path d="M1.5 {H-1.5} V1.5 H{W-1.5}" fill="none" stroke="#ffffff"/>
 <path d="M1.5 {H-1.5} H{W-1.5} V1.5" fill="none" stroke="#989898"/>
 <g transform="translate({tx:.2f} {ty:.2f}) scale({sc:.4f})">
 {letters}
 {leaves}
 </g>
</svg>
'''
open(out, "w").write(svg)
