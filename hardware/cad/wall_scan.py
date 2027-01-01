#!/usr/bin/env python3
"""Radial plastic thickness of a ball half over the whole sphere, from its mesh in ball position.
Rays start at the centre, every 3 degrees round and every 0.5 mm of height, so a thin line cannot be missed.
.venv-cad/bin/python hardware/cad/wall_scan.py <half.stl> [...]"""
import math
import struct
import sys

import numpy as np

R = 50.0


def tris(f):
    b = open(f, "rb").read()
    n = struct.unpack("<I", b[80:84])[0]
    return np.frombuffer(b[84:84 + 50*n], dtype=np.dtype([("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")]))["v"].astype(float)


def scan(f, zs, azs):
    """thickness[z, az], counting only plastic outside radius 43.5"""
    v = tris(f)
    v = v[np.linalg.norm(v, axis=2).max(1) > 43.4]
    a, b, c = v[:, 0], v[:, 1], v[:, 2]
    n1, n2, n3 = np.cross(b, c), np.cross(c, a), np.cross(a, b)
    det = (a*n1).sum(1)
    ok = abs(det) > 1e-9
    n1, n2, n3, det = n1[ok]/det[ok, None], n2[ok]/det[ok, None], n3[ok]/det[ok, None], det[ok]
    out = np.zeros((len(zs), len(azs)))
    for i, z in enumerate(zs):
        r = math.sqrt(R*R - z*z)
        d = np.stack([r*np.cos(np.radians(azs)), r*np.sin(np.radians(azs)), np.full(len(azs), z)], 1)/R
        u, w, t = d@n1.T, d@n2.T, d@n3.T
        hit = (u >= 0) & (w >= 0) & (t >= 0)
        for j in range(len(azs)):
            h = hit[j]
            rad = 1/(u[j, h] + w[j, h] + t[j, h])       # distance along the ray
            s = np.sign(det[h])                         # leaving (+) or entering (-) the plastic
            out[i, j] = (s*np.maximum(rad, 43.5)).sum()
    return out


if __name__ == "__main__":
    for f in sys.argv[1:]:
        z0, z1 = tris(f)[:, :, 2].min(), tris(f)[:, :, 2].max()
        zs = np.arange(max(z0, -47.0) + .27, min(z1, 47.0), .5)
        azs = np.arange(.6, 360, 3.0)
        t = scan(f, zs, azs)
        print(f, "| thinnest", t.min().round(2), "| share of points under 1.0 mm:", f"{(t < 1.0).mean():.2%}")
        for i in np.argsort(t.min(1))[:6]:
            j = np.where(t[i] < 1.0)[0]
            print(f"   z {zs[i]:6.2f}: min {t[i].min():.2f} at az {azs[t[i].argmin()]:.0f}; under 1.0 mm at {len(j)} of {len(azs)} azimuths", [int(azs[k]) for k in j][:40])
