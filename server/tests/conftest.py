import os
import sys
import tempfile
from pathlib import Path

SERVER = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(SERVER))
sys.path.insert(0, str(SERVER / "tests"))

# Never reach the real Claude API from tests: force offline unless a test injects a mock client.
os.environ["SMARTBALL_OFFLINE"] = "1"
for k in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "DATABASE_URL"):
    os.environ.pop(k, None)
# Never touch server/data/smartball.db (or a Railway DATABASE_URL) from tests (test_v1.py also gives each test its own DB).
os.environ["SMARTBALL_DB"] = os.path.join(tempfile.mkdtemp(prefix="smartball-test-"), "smartball.db")

VISION_STATS: dict[str, list[float]] = {}
TRACK_MS: list[float] = []  # /vision/track per-frame time on synthetic 640 px frames


def pytest_terminal_summary(terminalreporter):
    tr = terminalreporter
    if TRACK_MS:
        t = sorted(TRACK_MS)
        tr.section("SmartBall /vision/track speed (synthetic 640x480 frames)")
        tr.write_line(f"n={len(t)}  median={t[len(t) // 2]:.1f} ms  p95={t[int(0.95 * (len(t) - 1))]:.1f} ms  "
                      f"max={t[-1]:.1f} ms")
    if not VISION_STATS:
        return
    tr.section("SmartBall vision accuracy (synthetic photos)")
    allv = []
    for mat, errs in sorted(VISION_STATS.items()):
        allv += errs
        errs_s = sorted(errs)
        p95 = errs_s[int(0.95 * (len(errs_s) - 1))]
        tr.write_line(f"{mat:14s} n={len(errs):3d}  mean={sum(errs)/len(errs):5.2f} mm  "
                      f"p95={p95:5.2f} mm  max={max(errs):5.2f} mm")
    tr.write_line(f"{'ALL':14s} n={len(allv):3d}  mean={sum(allv)/len(allv):5.2f} mm  max={max(allv):5.2f} mm")
