#!/usr/bin/env python3
"""Bench client for SmartBall BLE protocol v1 (docs/spec/README.md §1).

Connects to SmartBall-A (or --name), prints every event/status/ack, and sends
commands typed on the keyboard.

    .venv/bin/python tools/ble_v1_client.py               # SmartBall-A
    .venv/bin/python tools/ble_v1_client.py --name SmartBall-B --log run.csv

Keyboard (the id is added automatically, 1..999):
    led 255 0 0      vib 300      pat OK|FAIL|TICK|BOOM|GO|CAPTURE
    mode GAME|IDLE   arm SBR|SPN|MOV|STP|SHK|IMP|THR
    off              (= led 0 0 0)
    C,5,VIB,100      (raw line, sent as typed)
    stats            (event counts)   q (quit)

The old listener tools/ble_event_client.py (SmartBall-V1 firmware) still works.
"""

from __future__ import annotations

import argparse
import asyncio
import csv
import sys
import time
from collections import Counter
from datetime import datetime

from bleak import BleakClient, BleakScanner

EVENT_UUID = "12345678-1234-5678-1234-56789abcdef1"
COMMAND_UUID = "12345678-1234-5678-1234-56789abcdef2"

EVENT_HELP = {
    "SHK": lambda v: f"shake intensity {v[0]}",
    "MOV": lambda v: "started moving",
    "STP": lambda v: f"stopped (quiet {v[0]} ms)",
    "SBR": lambda v: f"still-break after holding {v[0]} ms",
    "SPN": lambda v: f"spin max {v[0]} rpm, {v[1]} turns" if len(v) > 1 else "spin",
    "IMP": lambda v: f"impact {v[0]} g",
    "THR": lambda v: f"free fall {v[0]} ms",
}


def stamp() -> str:
    return datetime.now().astimezone().strftime("%H:%M:%S.%f")[:-3]


class Session:
    def __init__(self, log_path: str | None) -> None:
        self.next_id = 1
        self.pending: dict[int, tuple[str, float]] = {}
        self.boot: str | None = None
        self.last_seq: int | None = None
        self.seen: set[tuple[str, int]] = set()
        self.counts: Counter[str] = Counter()
        self.log_file = open(log_path, "a", newline="") if log_path else None
        self.log = csv.writer(self.log_file) if self.log_file else None

    def take_id(self) -> int:
        command_id = self.next_id
        self.next_id = 1 if self.next_id >= 999 else self.next_id + 1
        return command_id

    def record(self, direction: str, text: str) -> None:
        if self.log:
            self.log.writerow([datetime.now().astimezone().isoformat(timespec="milliseconds"), direction, text])
            self.log_file.flush()

    def on_message(self, text: str) -> None:
        self.record("RX", text)
        parts = text.split(",")
        kind = parts[0]
        note = ""
        if kind == "E" and len(parts) >= 3:
            seq = int(parts[1]) if parts[1].isdigit() else -1
            name, values = parts[2], parts[3:]
            key = (self.boot or "?", seq)
            if key in self.seen:
                print(f"{stamp()}  {text:<22} (duplicate, ignored)", flush=True)
                return
            self.seen.add(key)
            if self.last_seq is not None and seq != (self.last_seq + 1) % 65536:
                note = f"  [seq gap: last {self.last_seq}]"
            self.last_seq = seq
            self.counts[name] += 1
            describe = EVENT_HELP.get(name)
            note = (describe(values) if describe else "unknown event") + note
        elif kind == "S" and len(parts) >= 4:
            if self.boot is not None and parts[1] != self.boot:
                note = "REBOOTED, "
                self.last_seq = None
            self.boot = parts[1]
            battery = "unknown" if parts[3] == "-1" else f"{parts[3]}%"
            note += f"status boot={parts[1]} fw={parts[2]} battery={battery}"
        elif kind == "A" and len(parts) >= 3:
            command_id = int(parts[1]) if parts[1].isdigit() else 0
            sent = self.pending.pop(command_id, None)
            if sent:
                note = f"ack for {sent[0]} in {(time.monotonic() - sent[1]) * 1000:.0f} ms"
            else:
                note = "ack (unknown id)"
        print(f"{stamp()}  {text:<22} {note}", flush=True)

    def build(self, line: str) -> str | None:
        """Turns keyboard input into a C,<id>,... line (None = not a command)."""
        line = line.strip()
        if not line:
            return None
        if line.upper().startswith("C,"):
            return line
        words = line.replace(",", " ").split()
        verb = words[0].upper()
        args = [w.upper() for w in words[1:]]
        if verb == "OFF":
            verb, args = "LED", ["0", "0", "0"]
        if verb not in {"LED", "VIB", "PAT", "MODE", "ARM"}:
            print("  ? try: led 255 0 0 | vib 300 | pat OK | mode GAME | arm SBR | off | q")
            return None
        return ",".join(["C", str(self.take_id()), verb, *args])


def watch_keyboard(queue: asyncio.Queue[str]) -> None:
    """Feeds stdin lines into the queue without a blocking thread (macOS/Linux)."""
    loop = asyncio.get_running_loop()

    def on_readable() -> None:
        line = sys.stdin.readline()
        if line == "":  # EOF (Ctrl-D)
            loop.remove_reader(sys.stdin)
            line = "q"
        queue.put_nowait(line)

    loop.add_reader(sys.stdin, on_readable)


async def run(args: argparse.Namespace) -> None:
    print(f"Scanning for {args.name} ...")
    device = await BleakScanner.find_device_by_filter(
        lambda d, adv: adv.local_name == args.name or d.name == args.name,
        timeout=args.scan_timeout,
    )
    if device is None:
        raise SystemExit(f"BLE device not found: {args.name}")
    print(f"Found {device.name or args.name} ({device.address})")

    session = Session(args.log)
    disconnected = asyncio.Event()

    def on_notify(_char, data: bytearray) -> None:
        session.on_message(data.decode("ascii", errors="replace"))

    async with BleakClient(device, disconnected_callback=lambda _c: disconnected.set()) as client:
        print("Connected. Type commands (q to quit).")
        await client.start_notify(EVENT_UUID, on_notify)

        async def send(text: str) -> None:
            parts = text.split(",")
            if len(parts) > 1 and parts[1].isdigit():
                session.pending[int(parts[1])] = (text, time.monotonic())
            if len(text.encode()) > 20:
                print(f"  note: {len(text.encode())} bytes (> 20, spec limit)")
            session.record("TX", text)
            print(f"{stamp()}  -> {text}", flush=True)
            await client.write_gatt_char(COMMAND_UUID, text.encode("ascii"), response=True)

        for preset in args.cmd or []:
            built = session.build(preset)
            if built:
                await send(built)

        queue: asyncio.Queue[str] = asyncio.Queue()
        watch_keyboard(queue)
        try:
            while not disconnected.is_set():
                getter = asyncio.create_task(queue.get())
                waiter = asyncio.create_task(disconnected.wait())
                done, _ = await asyncio.wait({getter, waiter}, return_when=asyncio.FIRST_COMPLETED)
                for task in (getter, waiter):
                    if task not in done:
                        task.cancel()
                if getter not in done:
                    break
                line = getter.result().strip()
                if line.lower() in {"q", "quit", "exit"}:
                    break
                if line.lower() == "stats":
                    print(f"  events: {dict(session.counts)}")
                    continue
                built = session.build(line)
                if built:
                    try:
                        await send(built)
                    except Exception as error:  # noqa: BLE001 - bench tool, show and continue
                        print(f"  write failed: {error}")
        finally:
            asyncio.get_running_loop().remove_reader(sys.stdin)
            if client.is_connected:
                await client.stop_notify(EVENT_UUID)

    if disconnected.is_set():
        print("Ball disconnected.")
    print(f"Events: {dict(session.counts)}")
    if session.log_file:
        session.log_file.close()


def main() -> None:
    parser = argparse.ArgumentParser(description="SmartBall BLE v1 bench client")
    parser.add_argument("--name", default="SmartBall-A")
    parser.add_argument("--scan-timeout", type=float, default=10.0)
    parser.add_argument("--log", help="append RX/TX lines to this CSV file")
    parser.add_argument("--cmd", action="append", help="command to send right after connecting (repeatable)")
    try:
        asyncio.run(run(parser.parse_args()))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
