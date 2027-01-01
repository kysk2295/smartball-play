#!/usr/bin/env python3

import argparse
import csv
import json
import statistics
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = PROJECT_ROOT / "data" / "reliability"


def percentile(values: list[float], fraction: float) -> float:
    if not values:
        return 0
    ordered = sorted(values)
    index = min(len(ordered) - 1, round((len(ordered) - 1) * fraction))
    return ordered[index]


def load_records(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as source:
        return list(csv.DictReader(source))


def split_batches(events: list[dict], gap_seconds: float) -> list[list[dict]]:
    batches: list[list[dict]] = []
    for event in events:
        elapsed = float(event["elapsed_seconds"])
        if not batches or elapsed - float(batches[-1][-1]["elapsed_seconds"]) >= gap_seconds:
            batches.append([event])
        else:
            batches[-1].append(event)
    return batches


def analyze(path: Path, expected_per_batch: int, batch_gap_seconds: float) -> dict:
    records = load_records(path)
    events = [record for record in records if record["record_type"] == "shake"]
    status_records = [record for record in records if record["record_type"] == "ble_status"]
    session_start = next((record for record in records if record["record_type"] == "session_start"), None)
    session_end = next((record for record in reversed(records) if record["record_type"] == "session_end"), None)
    duration_target = 0
    if session_start and session_start["detail"].startswith("duration="):
        duration_target = int(session_start["detail"].split("=", 1)[1])

    sequence_epochs: list[list[int]] = []
    start_new_epoch = True
    previous_ble_status = session_start["ble_status"] if session_start else ""
    for record in records:
        if record["record_type"] == "ble_status":
            current_status = record["ble_status"]
            if previous_ble_status != "connected" and current_status == "connected":
                start_new_epoch = True
            previous_ble_status = current_status
        elif record["record_type"] == "shake":
            if start_new_epoch or not sequence_epochs:
                sequence_epochs.append([])
                start_new_epoch = False
            sequence_epochs[-1].append(int(record["sequence"]))

    sequences = [sequence for epoch in sequence_epochs for sequence in epoch]
    intensities = [float(event["intensity"]) for event in events]
    duplicates = sum(len(epoch) - len(set(epoch)) for epoch in sequence_epochs)
    estimated_missing = sum(int(event["estimated_gap"] or 0) for event in events)
    out_of_order = 0
    for epoch in sequence_epochs:
        seen_sequences = set()
        last_unique_sequence = None
        for sequence in epoch:
            if sequence in seen_sequences:
                continue
            if last_unique_sequence is not None and sequence < last_unique_sequence:
                out_of_order += 1
            seen_sequences.add(sequence)
            last_unique_sequence = sequence
    batches = split_batches(events, batch_gap_seconds)
    batch_counts = [len(batch) for batch in batches]
    within_batch_intervals = []
    for batch in batches:
        elapsed_values = [float(event["elapsed_seconds"]) for event in batch]
        within_batch_intervals.extend(
            (current - previous) * 1000 for previous, current in zip(elapsed_values, elapsed_values[1:])
        )

    disconnects = 0
    reconnects = 0
    disconnected_at = None
    disconnect_durations = []
    last_status = session_start["ble_status"] if session_start else ""
    for record in status_records:
        status = record["ble_status"]
        elapsed = float(record["elapsed_seconds"])
        if last_status == "connected" and status != "connected":
            disconnects += 1
            disconnected_at = elapsed
        elif last_status != "connected" and status == "connected":
            reconnects += 1
            if disconnected_at is not None:
                disconnect_durations.append(elapsed - disconnected_at)
                disconnected_at = None
        last_status = status

    last_elapsed = max((float(record["elapsed_seconds"]) for record in records), default=0)
    if disconnected_at is not None:
        disconnect_durations.append(max(0, last_elapsed - disconnected_at))

    expected_total = expected_per_batch * len(batches)
    ended_reason = session_end["detail"] if session_end else ""
    complete = ended_reason == "duration_complete" and last_elapsed >= max(0, duration_target - 2)
    transport_pass = duplicates == 0 and estimated_missing == 0 and out_of_order == 0
    reconnect_pass = disconnects == 0 or reconnects >= disconnects

    return {
        "source": str(path),
        "status": "complete" if complete else "in_progress",
        "targetDurationSeconds": duration_target,
        "observedDurationSeconds": round(last_elapsed, 3),
        "endedReason": ended_reason,
        "eventCount": len(events),
        "uniqueSequenceCount": sum(len(set(epoch)) for epoch in sequence_epochs),
        "firstSequence": sequences[0] if sequences else None,
        "lastSequence": sequences[-1] if sequences else None,
        "sequenceRanges": [
            {"first": epoch[0], "last": epoch[-1], "count": len(epoch)} for epoch in sequence_epochs if epoch
        ],
        "duplicateCount": duplicates,
        "estimatedMissing": estimated_missing,
        "outOfOrderCount": out_of_order,
        "batchGapSeconds": batch_gap_seconds,
        "batchCounts": batch_counts,
        "expectedPerBatch": expected_per_batch,
        "expectedTotal": expected_total,
        "detectionDelta": len(events) - expected_total,
        "intensity": {
            "min": round(min(intensities), 3) if intensities else 0,
            "mean": round(statistics.fmean(intensities), 3) if intensities else 0,
            "median": round(statistics.median(intensities), 3) if intensities else 0,
            "max": round(max(intensities), 3) if intensities else 0,
        },
        "withinBatchIntervalMs": {
            "mean": round(statistics.fmean(within_batch_intervals), 1) if within_batch_intervals else 0,
            "p95": round(percentile(within_batch_intervals, 0.95), 1),
            "max": round(max(within_batch_intervals), 1) if within_batch_intervals else 0,
        },
        "disconnectCount": disconnects,
        "reconnectCount": reconnects,
        "disconnectDurationsSeconds": [round(value, 3) for value in disconnect_durations],
        "transportPass": transport_pass,
        "reconnectPass": reconnect_pass,
        "overallPass": complete and transport_pass and reconnect_pass,
    }


def render_report(summary: dict) -> str:
    status = "완료" if summary["status"] == "complete" else "진행 중"
    transport = "통과" if summary["transportPass"] else "실패"
    reconnect = "통과" if summary["reconnectPass"] else "실패"
    overall = "통과" if summary["overallPass"] else "판정 보류" if status == "진행 중" else "실패"
    return f"""# SmartBall BLE 안정성 시험 보고서

- 상태: {status}
- 원본: `{summary['source']}`
- 관찰 시간: {summary['observedDurationSeconds']:.1f}초 / 목표 {summary['targetDurationSeconds']}초
- 종료 사유: `{summary['endedReason'] or '아직 종료되지 않음'}`

## 이벤트

- 총 이벤트: {summary['eventCount']}개
- 고유 시퀀스: {summary['uniqueSequenceCount']}개
- 연결 구간별 시퀀스: {summary['sequenceRanges']}
- 묶음별 감지 수: {summary['batchCounts']} (묶음당 기대 {summary['expectedPerBatch']}회)
- 기대 대비 차이: {summary['detectionDelta']:+d}
- 강도 min / mean / median / max: {summary['intensity']['min']} / {summary['intensity']['mean']} / {summary['intensity']['median']} / {summary['intensity']['max']}

## 통신 품질

- 중복: {summary['duplicateCount']}개
- 누락 추정: {summary['estimatedMissing']}개
- 순서 역전: {summary['outOfOrderCount']}개
- 묶음 내 수신 간격 평균 / p95 / 최대: {summary['withinBatchIntervalMs']['mean']} / {summary['withinBatchIntervalMs']['p95']} / {summary['withinBatchIntervalMs']['max']}ms
- 연결 끊김 / 재연결: {summary['disconnectCount']} / {summary['reconnectCount']}
- 단절 시간: {summary['disconnectDurationsSeconds']}

## 판정

- 패킷 무결성: {transport}
- 재연결: {reconnect}
- 종합: {overall}
"""


def latest_csv() -> Path:
    candidates = sorted(DATA_DIR.glob("*_ble_reliability.csv"), key=lambda item: item.stat().st_mtime, reverse=True)
    if not candidates:
        raise FileNotFoundError(f"No reliability CSV files in {DATA_DIR}")
    return candidates[0]


def main() -> None:
    parser = argparse.ArgumentParser(description="Analyze a SmartBall BLE reliability CSV.")
    parser.add_argument("csv_path", nargs="?", type=Path)
    parser.add_argument("--expected-per-batch", type=int, default=10)
    parser.add_argument("--batch-gap-seconds", type=float, default=15)
    arguments = parser.parse_args()
    path = (arguments.csv_path or latest_csv()).resolve()
    summary = analyze(path, arguments.expected_per_batch, arguments.batch_gap_seconds)
    json_path = path.with_suffix(".summary.json")
    report_path = path.with_suffix(".report.md")
    json_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    report_path.write_text(render_report(summary), encoding="utf-8")
    print(json.dumps({"summary": str(json_path), "report": str(report_path), **summary}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
