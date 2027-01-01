// SmartBall Phase 4 (spec v1) — every tunable value lives here.
//
// This header is pure C++ (no Arduino.h) so the host unit tests can include it.
// Units: g = gravity, dps = degrees per second, ms = milliseconds.
#pragma once

#include <stdint.h>

// ---------------------------------------------------------------------------
// Build-time switches
// ---------------------------------------------------------------------------

// Which ball this is: 'A' or 'B'. Changes the BLE name and the CAPTURE colour.
// Build ball B with: arduino-cli compile ... --build-property "build.extra_flags=-DSB_BALL_ID_B"
#if defined(SB_BALL_ID_B)
#define SB_BALL_LETTER 'B'
#define SB_BALL_NAME "SmartBall-B"
#else
#define SB_BALL_LETTER 'A'
#define SB_BALL_NAME "SmartBall-A"
#endif

// 1 = print raw 6-axis CSV every sample on Serial (same columns as
// SmartBallPhase1IMU, so tools/capture_imu.py can record it). Events still run.
#ifndef SB_STREAM_RAW
#define SB_STREAM_RAW 0
#endif

// 1 = read the battery through the XIAO divider (P0.14 LOW + P0.31 ADC).
// Matched the multimeter on ball A (2026-12-26). 0 sends -1 = unknown.
#ifndef SB_READ_BATTERY
#define SB_READ_BATTERY 1
#endif

// Firmware version string sent in the S message. Keep it <= 7 characters so
// "S,<boot>,<fw>,<batt>,<power>" fits in 20 bytes.
#define SB_FW_VERSION "4.2.0"

namespace cfg {

// ---------------------------------------------------------------------------
// Timing
// ---------------------------------------------------------------------------
constexpr uint32_t kSamplePeriodMs = 10;        // IMU read rate 100 Hz (GAME mode)
constexpr uint32_t kIdleSamplePeriodMs = 100;   // IMU read rate in IDLE mode (no events)
constexpr uint32_t kStatusPeriodMs = 30000;     // S message while connected
constexpr uint32_t kMaxSampleDtMs = 50;         // clamp dt when integrating gyro

// ---------------------------------------------------------------------------
// IMU full scale (LSM6DS3TR-C). Library default is already 16 g / 2000 dps;
// we set it explicitly so a library change cannot silently move thresholds.
// ---------------------------------------------------------------------------
constexpr uint16_t kAccelRangeG = 16;
constexpr uint16_t kGyroRangeDps = 2000;
constexpr float kGyroSaturationDps = 1990.0f;   // any axis above this = clipped

// ---------------------------------------------------------------------------
// Gyro bias calibration (needed for SBR's 10 dps and for SPN). A 1 s window in
// which the ball is truly still sets the bias to the window mean. Runs at boot
// and whenever such a window happens again.
// ---------------------------------------------------------------------------
constexpr uint16_t kBiasWindowSamples = 100;    // 1 s at 100 Hz
constexpr float kBiasMaxAccelRangeG = 0.03f;    // per-axis max-min inside window
constexpr float kBiasMaxGyroRangeDps = 4.0f;    // per-axis max-min inside window
constexpr float kBiasMaxAbsDps = 25.0f;         // reject a "bias" bigger than this

// ---------------------------------------------------------------------------
// SHK — SHAKE v0.6, unchanged from SmartBallPhase3BLE (tuned on real data).
// It still sees one sample every 50 ms like the old loop (delay(50)).
// ---------------------------------------------------------------------------
constexpr uint32_t kShakeSamplePeriodMs = 50;
constexpr float kAccelDeltaThresholdG = 0.25f;
constexpr float kGyroMagnitudeThresholdDps = 150.0f;
constexpr float kReversalGyroThresholdDps = 180.0f;
constexpr float kReversalCosineThreshold = -0.6f;
constexpr float kRearmAccelDeltaThresholdG = 0.20f;
constexpr float kRearmGyroThresholdDps = 80.0f;
constexpr uint32_t kDetectionWindowMs = 800;
constexpr uint32_t kCooldownMs = 1000;
constexpr uint32_t kRearmQuietMs = 100;
constexpr uint32_t kMaxLockMs = 1500;
constexpr unsigned int kRequiredSpikes = 2;

// ---------------------------------------------------------------------------
// MOV / STP — two-state machine STILL <-> MOVING, always alternating.
// "Active" sample = accel |a|-1 change or gyro above the values below.
// ---------------------------------------------------------------------------
constexpr float kMoveAccelDeltaG = 0.10f;
constexpr float kMoveGyroDps = 30.0f;
constexpr uint32_t kMoveConfirmMs = 120;   // activity must last this long -> MOV
constexpr uint32_t kMoveGapMs = 60;        // short quiet gaps allowed while confirming
constexpr uint32_t kStopQuietMs = 700;     // quiet this long -> STP,<quiet ms>

// ---------------------------------------------------------------------------
// SBR — still-break (얼음 땡). Only after C,..,ARM,SBR. One event per ARM.
// Later: map rule "tolerance" EASY/NORMAL/HARD onto these two numbers.
// ---------------------------------------------------------------------------
constexpr float kSbrStillAccelG = 0.05f;   // |a - baseline| vector change
constexpr float kSbrStillGyroDps = 10.0f;  // bias-corrected gyro magnitude
constexpr uint32_t kSbrSettleMs = 300;     // must be still this long before "holding"
constexpr uint32_t kSbrBreakConfirmMs = 20;  // violation must last this long...
constexpr float kSbrHardBreakFactor = 3.0f;  // ...unless it is 3x the limit (instant)
constexpr float kSbrBaselineAlpha = 0.02f;   // slow drift forgiveness (tau ~0.5 s)

// ---------------------------------------------------------------------------
// SPN — spin (팽이). Only after C,..,ARM,SPN. One event per ARM.
// ---------------------------------------------------------------------------
constexpr float kSpinStartDps = 180.0f;       // 30 rpm
constexpr uint32_t kSpinStartConfirmMs = 250;
constexpr float kSpinStopDps = 60.0f;         // 10 rpm
constexpr uint32_t kSpinStopQuietMs = 400;
constexpr uint32_t kSpinMaxMs = 60000;        // force a report after 60 s
constexpr float kSpinAxisAlpha = 0.10f;       // spin-axis EMA
constexpr uint32_t kSpinMinTurns = 1;         // fewer turns = false start, keep armed

// ---------------------------------------------------------------------------
// IMP — impact. Peak |a| over the threshold, then refractory.
// Rule impact_level EASY/NORMAL/HARD = 3 / 2 / 1.5 g (see README open issue).
// ---------------------------------------------------------------------------
constexpr float kImpactThresholdG = 1.5f;   // lowest rule level (HARD); the app filters EASY/NORMAL by the reported g
constexpr uint32_t kImpactWindowMs = 40;      // max time to look for the peak
constexpr uint32_t kImpactRefractoryMs = 400;

// ---------------------------------------------------------------------------
// THR — free fall (throw candidate).
// ---------------------------------------------------------------------------
constexpr float kFreeFallEnterG = 0.30f;
constexpr float kFreeFallExitG = 0.50f;       // hysteresis
constexpr uint32_t kFreeFallMinMs = 80;
constexpr uint32_t kFreeFallCooldownMs = 300;

// ---------------------------------------------------------------------------
// Output hardware (H0.6 wiring)
// ---------------------------------------------------------------------------
constexpr uint16_t kLedCount = 13;            // 10 + 3 around the core (H0.8)
constexpr uint32_t kLedPowerSettleMs = 2;     // D2 HIGH -> wait before first data
// Current budget through the S8550 switch: scale colours so the whole strip
// stays under this. ~20 mA per colour channel at 255 (WS2812B datasheet).
constexpr uint16_t kLedMaxCurrentMa = 300;
constexpr uint16_t kLedMaPerChannel = 20;

constexpr uint16_t kVibMaxMs = 2000;
constexpr uint8_t kVibStrength = 0x7F;        // DRV2605 RTP value (signed format max)
constexpr uint16_t kVibMirrorMaxMs = 150;     // bare board: onboard LED blink length

// Battery (400 mAh LiPo, no power switch). Under Low the light and speaker stay off
// until the voltage is back over Ok, i.e. until it has been charged a little.
constexpr uint32_t kBatterySampleMs = 100;
constexpr float kBatterySmoothing = 1.0f / 64;  // ~6 s, so a loud word does not count as empty
constexpr int kBatteryPresentMv = 2500;
constexpr int kBatteryLowMv = 3500;
constexpr int kBatteryOkMv = 3650;
constexpr int kBatteryLowPercent = 5;
constexpr uint32_t kPowerStableMs = 700;      // 5 V / charging must hold this long to be reported

// Speaker (MAX98357A + 16 mm 8 ohm 1 W)
constexpr uint16_t kBeepMinHz = 200, kBeepMaxHz = 6000;
constexpr uint16_t kBeepMaxMs = 2000;
constexpr float kBeepLevel = 0.15f;           // a pure tone sounds loud
constexpr uint32_t kSoundTailMs = 80;         // silence before the amp goes off (no click)
constexpr uint32_t kSoundStallMs = 8000;      // no packets this long = the app is gone

constexpr uint8_t kOnboardMirrorMin = 64;     // channel >= this lights the onboard LED

}  // namespace cfg
