#!/usr/bin/env python3
"""Generate LEM's original opaque RGB alternate icon artwork; stdlib only."""
import math
import struct
import sys
import zlib
from pathlib import Path

PALETTES = {
    "onyx": ((32, 39, 55), (3, 5, 11), (218, 228, 245)),
    "ice": ((105, 204, 244), (26, 61, 139), (245, 254, 255)),
    "aurora": ((116, 80, 213), (12, 90, 116), (249, 244, 255)),
    "gold": ((105, 80, 33), (10, 12, 19), (251, 220, 150)),
    "pearl": ((245, 250, 255), (157, 183, 204), (26, 56, 91)),
    "ocean": ((25, 100, 242), (4, 20, 72), (236, 249, 255)),
}
# Stylized lowercase f made from a custom polygon, not copied icon artwork.
GLYPH = [(0.43,0.83),(0.43,0.53),(0.33,0.53),(0.33,0.41),
         (0.43,0.41),(0.43,0.34),(0.46,0.24),(0.53,0.19),
         (0.63,0.17),(0.73,0.18),(0.73,0.30),(0.64,0.30),
         (0.59,0.32),(0.57,0.37),(0.57,0.41),(0.72,0.41),
         (0.70,0.53),(0.57,0.53),(0.57,0.83)]

def inside(x, y):
    flag = False
    for i, (a,b) in enumerate(GLYPH):
        c,d = GLYPH[i-1]
        if (b > y) != (d > y) and x < (c-a)*(y-b)/(d-b)+a:
            flag = not flag
    return flag

def pixel(x,y,top,bottom,fg):
    t = min(1,max(0,0.15*x+0.85*y))
    glow = 40*math.exp(-((x-0.26)**2+(y-0.12)**2)/0.15)
    rim = 18*math.exp(-((math.hypot(x-0.5,y-0.5)-0.45)/0.018)**2)
    shine = 17*math.exp(-((y-0.18-0.13*x)/0.07)**2)
    bg = [min(255,max(0,round(a*(1-t)+b*t+glow+rim+shine))) for a,b in zip(top,bottom)]
    if inside(x,y):
        return tuple(fg)
    if inside(x-0.012,y-0.015):
        return tuple(round(c*0.65) for c in bg)
    return tuple(bg)

def chunk(name,data):
    return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data)&0xffffffff)

def render(path,size,palette):
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            samples = [pixel((x+dx)/size,(y+dy)/size,*palette)
                       for dx,dy in ((.25,.25),(.75,.25),(.25,.75),(.75,.75))]
            raw.extend(round(sum(p[c] for p in samples)/4) for c in range(3))
    data = b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",size,size,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b"")
    path.write_bytes(data)

def main():
    dest = Path(sys.argv[1])
    dest.mkdir(parents=True,exist_ok=True)
    for name,palette in PALETTES.items():
        for suffix,size in (("@2x",120),("@3x",180),("-iPad@2x",152),("-iPadPro@2x",167)):
            render(dest / ("fbplus_lem_"+name+suffix+".png"),size,palette)

if __name__ == "__main__":
    main()
