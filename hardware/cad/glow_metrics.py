#!/usr/bin/env python3
"""Re-measure glow_study renders with the equator seam band excluded.

python glow_metrics.py <render_dir>  -> prints a JSON list, one row per image.
Metrics on the ball silhouette (rim 6 % and a vertical seam band removed):
  cv        std / mean of brightness (lower = more even)
  hot       98th percentile / median (how much bright spots stand out; 1 = none)
  dark      share of the ball darker than half the median
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np

SEAM_HALF_PX = 12


def load_rgba(path):
    w = h = 420
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", str(path), "-f", "rawvideo",
                          "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(h, w, 4).astype(np.float32)/255.0


rows = []
for path in sorted(Path(sys.argv[1]).glob("*.png")):
    config, dens, view = path.stem.rsplit("_", 2)[0], path.stem.rsplit("_", 2)[1][1:], path.stem.rsplit("_", 2)[2]
    px = load_rgba(path)
    a = px[..., 3]
    lum = 0.2126*px[..., 0] + 0.7152*px[..., 1] + 0.0722*px[..., 2]
    mask = a > 0.995
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    cy, cx = np.argwhere(mask).mean(axis=0)
    r = np.sqrt((yy - cy)**2 + (xx - cx)**2)
    mask &= r < 0.94*np.sqrt(mask.sum()/np.pi)
    mask &= np.abs(xx - cx) > SEAM_HALF_PX
    v = lum[mask]
    med = float(np.median(v))
    rows.append({"config": config, "density": float(dens), "view": view,
                 "mean": round(float(v.mean()), 4), "cv": round(float(v.std()/v.mean()), 3),
                 "hot": round(float(np.percentile(v, 98))/med, 2),
                 "dark": round(float((v < 0.5*med).mean()), 3)})
print(json.dumps(rows))
