#!/usr/bin/env python3

import argparse
import asyncio
from datetime import datetime

from bleak import BleakClient, BleakScanner


EVENT_CHARACTERISTIC_UUID = "12345678-1234-5678-1234-56789abcdef1"


async def run(device_name: str, duration_seconds: float) -> None:
    print(f"Scanning for {device_name}...")
    device = await BleakScanner.find_device_by_filter(
        lambda candidate, advertisement: advertisement.local_name == device_name
        or candidate.name == device_name,
        timeout=10.0,
    )
    if device is None:
        raise SystemExit(f"BLE device not found: {device_name}")

    print(f"Found {device.name or device_name}: {device.address}")
    received_events: list[str] = []

    def on_event(_characteristic, data: bytearray) -> None:
        payload = data.decode("utf-8", errors="replace")
        received_events.append(payload)
        now = datetime.now().astimezone().isoformat(timespec="milliseconds")
        print(f"{now} EVENT {payload}", flush=True)

    async with BleakClient(device) as client:
        print(f"Connected: {client.is_connected}")
        await client.start_notify(EVENT_CHARACTERISTIC_UUID, on_event)
        print(f"Listening for {duration_seconds:.0f} seconds...")
        await asyncio.sleep(duration_seconds)
        await client.stop_notify(EVENT_CHARACTERISTIC_UUID)

    print(f"Disconnected. Events received: {len(received_events)}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Receive SmartBall BLE events.")
    parser.add_argument("--name", default="SmartBall-V1")
    parser.add_argument("--seconds", type=float, default=15.0)
    arguments = parser.parse_args()
    asyncio.run(run(arguments.name, arguments.seconds))


if __name__ == "__main__":
    main()
