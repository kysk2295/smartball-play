#!/usr/bin/env python3

import argparse
import csv
import json
import math
import os
import select
import statistics
import termios
import time
from pathlib import Path


FIELDS = [
    "timestamp_ms",
    "ax_g",
    "ay_g",
    "az_g",
    "gx_dps",
    "gy_dps",
    "gz_dps",
    "magnitude_g",
]


def configure_serial(file_descriptor: int) -> None:
    attributes = termios.tcgetattr(file_descriptor)
    attributes[0] = 0
    attributes[1] = 0
    attributes[2] &= ~(termios.CSIZE | termios.PARENB | termios.CSTOPB)
    attributes[2] |= termios.CS8 | termios.CLOCAL | termios.CREAD
    attributes[3] = 0
    attributes[4] = termios.B115200
    attributes[5] = termios.B115200
    attributes[6][termios.VMIN] = 0
    attributes[6][termios.VTIME] = 0
    termios.tcsetattr(file_descriptor, termios.TCSANOW, attributes)


def parse_sample(line: str) -> list[float] | None:
    values = line.strip().split(",")
    if len(values) != len(FIELDS):
        return None

    try:
        return [float(value) for value in values]
    except ValueError:
        return None


def capture(port: str, duration_seconds: float) -> list[list[float]]:
    file_descriptor = os.open(port, os.O_RDONLY | os.O_NOCTTY | os.O_NONBLOCK)
    configure_serial(file_descriptor)

    samples: list[list[float]] = []
    buffer = ""
    deadline = time.monotonic() + duration_seconds

    try:
        while time.monotonic() < deadline:
            remaining = max(0.0, deadline - time.monotonic())
            readable, _, _ = select.select([file_descriptor], [], [], min(0.2, remaining))
            if not readable:
                continue

            chunk = os.read(file_descriptor, 4096).decode("utf-8", errors="ignore")
            buffer += chunk.replace("\r", "")

            while "\n" in buffer:
                line, buffer = buffer.split("\n", 1)
                sample = parse_sample(line)
                if sample is not None:
                    samples.append(sample)
    finally:
        os.close(file_descriptor)

    return samples


def summarize(samples: list[list[float]]) -> dict[str, float | int]:
    magnitudes = [sample[7] for sample in samples]
    gyro_magnitudes = [
        math.sqrt(sample[4] ** 2 + sample[5] ** 2 + sample[6] ** 2)
        for sample in samples
    ]

    return {
        "samples": len(samples),
        "magnitude_mean_g": round(statistics.fmean(magnitudes), 4),
        "magnitude_min_g": round(min(magnitudes), 4),
        "magnitude_max_g": round(max(magnitudes), 4),
        "magnitude_std_g": round(statistics.pstdev(magnitudes), 4),
        "max_abs_magnitude_delta_g": round(max(abs(value - 1.0) for value in magnitudes), 4),
        "gyro_magnitude_mean_dps": round(statistics.fmean(gyro_magnitudes), 3),
        "gyro_magnitude_max_dps": round(max(gyro_magnitudes), 3),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Capture SmartBall IMU CSV samples.")
    parser.add_argument("--port", default="/dev/cu.usbmodem1101")
    parser.add_argument("--seconds", type=float, default=5.0)
    parser.add_argument("--output", type=Path, required=True)
    arguments = parser.parse_args()

    samples = capture(arguments.port, arguments.seconds)
    if not samples:
        raise SystemExit("No valid IMU samples received.")

    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    with arguments.output.open("w", newline="", encoding="utf-8") as output_file:
        writer = csv.writer(output_file)
        writer.writerow(FIELDS)
        writer.writerows(samples)

    summary = summarize(samples)
    summary["output"] = str(arguments.output)
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
