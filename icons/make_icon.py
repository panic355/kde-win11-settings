#!/usr/bin/env python3
"""Generates org.qt-project.kde-win11-settings.svg: a gradient cog with a hub, Fluent-ish style."""
import math

C = 128            # center
TEETH = 8
R_OUT, R_ROOT = 104, 82
TIP_HALF, ROOT_HALF = 8.5, 13.5     # half-width of a tooth in degrees at tip / at root
HOLE, HUB = 44, 27

def pt(r, deg):
    a = math.radians(deg - 90)
    return f"{C + r * math.cos(a):.2f},{C + r * math.sin(a):.2f}"

d = []
step = 360 / TEETH
for i in range(TEETH):
    a = i * step
    pts = [pt(R_ROOT, a - ROOT_HALF), pt(R_OUT, a - TIP_HALF), pt(R_OUT, a + TIP_HALF), pt(R_ROOT, a + ROOT_HALF)]
    d.append(("M" if i == 0 else "L") + " L".join(pts))
    # arc along the root circle to the next tooth
    d.append(f"A{R_ROOT},{R_ROOT} 0 0 1 {pt(R_ROOT, a + step - ROOT_HALF)}")
gear = " ".join(d) + " Z"
hole = f"M{C + HOLE},{C} A{HOLE},{HOLE} 0 1 0 {C - HOLE},{C} A{HOLE},{HOLE} 0 1 0 {C + HOLE},{C} Z"

svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <defs>
    <linearGradient id="body" x1="0.15" y1="0.05" x2="0.85" y2="0.95">
      <stop offset="0" stop-color="#7bdcff"/>
      <stop offset="0.45" stop-color="#2f95ff"/>
      <stop offset="1" stop-color="#4f46e5"/>
    </linearGradient>
    <linearGradient id="gloss" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#ffffff" stop-opacity="0.45"/>
      <stop offset="0.5" stop-color="#ffffff" stop-opacity="0"/>
    </linearGradient>
    <linearGradient id="hub" x1="0.2" y1="0.1" x2="0.8" y2="0.9">
      <stop offset="0" stop-color="#ffffff"/>
      <stop offset="1" stop-color="#d4e6ff"/>
    </linearGradient>
    <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#1e3a8a" stop-opacity="0.15"/>
      <stop offset="1" stop-color="#1e3a8a" stop-opacity="0.45"/>
    </linearGradient>
    <linearGradient id="well" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#1e40af"/>
      <stop offset="1" stop-color="#3b5bdb"/>
    </linearGradient>
    <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="5" stdDeviation="5" flood-color="#0b1b4d" flood-opacity="0.35"/>
    </filter>
    <filter id="hubShadow" x="-30%" y="-30%" width="160%" height="160%">
      <feDropShadow dx="0" dy="2.5" stdDeviation="2.5" flood-color="#0b1b4d" flood-opacity="0.4"/>
    </filter>
    <clipPath id="gearClip"><path d="{gear} {hole}" clip-rule="evenodd"/></clipPath>
  </defs>

  <!-- cog body; the round-joined stroke softens the teeth corners -->
  <g filter="url(#shadow)">
    <path d="{gear} {hole}" fill="url(#body)" fill-rule="evenodd"
          stroke="url(#body)" stroke-width="12" stroke-linejoin="round"/>
  </g>
  <!-- top light -->
  <rect x="0" y="0" width="256" height="256" fill="url(#gloss)" clip-path="url(#gearClip)"/>
  <!-- fill the hole so the icon looks the same on dark and light panels -->
  <circle cx="{C}" cy="{C}" r="{HOLE + 1}" fill="url(#well)"/>
  <!-- inner rim of the hole -->
  <circle cx="{C}" cy="{C}" r="{HOLE - 6}" fill="none" stroke="url(#rim)" stroke-width="3"/>
  <!-- hub -->
  <circle cx="{C}" cy="{C}" r="{HUB}" fill="url(#hub)" filter="url(#hubShadow)"/>
  <circle cx="{C}" cy="{C}" r="{HUB - 11}" fill="none" stroke="#2f95ff" stroke-opacity="0.55" stroke-width="5"/>
</svg>
'''
open("org.qt-project.kde-win11-settings.svg", "w").write(svg)
print("wrote org.qt-project.kde-win11-settings.svg")
