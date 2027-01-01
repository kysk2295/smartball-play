// Motion detectors for spec v1 events. Pure C++ (no Arduino) so the same code
// runs in host tests with synthetic samples.
#pragma once

#include <stdint.h>

#include "Protocol.h"

namespace motion {

struct ImuSample {
  uint32_t tMs = 0;
  float ax = 0, ay = 0, az = 0;  // g
  float gx = 0, gy = 0, gz = 0;  // dps (raw, bias not removed)
};

// Collects events produced by one update() call.
struct EventList {
  static constexpr int kCap = 8;
  proto::MotionEvent items[kCap];
  int count = 0;
  void push(proto::EventKind kind, uint32_t a = 0, uint32_t b = 0) {
    if (count < kCap) {
      items[count].kind = kind;
      items[count].a = a;
      items[count].b = b;
      ++count;
    }
  }
};

// Values shared by all detectors for one sample.
struct Derived {
  float accelMagnitude = 1.0f;  // |a| in g
  float accelDelta = 0.0f;      // ||a| - 1|
  float rawGyroMagnitude = 0.0f;
  float gx = 0, gy = 0, gz = 0;  // bias-corrected dps
  float gyroMagnitude = 0.0f;    // bias-corrected
  uint32_t dtMs = 0;
};

// Estimates the gyro zero-rate offset from 1 s windows where nothing moves.
class GyroBias {
 public:
  void add(const ImuSample& s);
  bool calibrated() const { return calibrated_; }
  float bx = 0, by = 0, bz = 0;

 private:
  void resetWindow();
  uint16_t n_ = 0;
  float sum_[3] = {0, 0, 0};
  float gMin_[3], gMax_[3], aMin_[3], aMax_[3];
  bool calibrated_ = false;
};

// SHAKE v0.6 ported 1:1 from SmartBallPhase3BLE (fed every 50 ms, raw gyro).
class ShakeDetector {
 public:
  void reset();
  void update(const ImuSample& s, const Derived& d, EventList& out);

 private:
  void emit(uint32_t now, float intensity, EventList& out);
  void clearWindows();
  bool fed_ = false;
  uint32_t lastFedAt_ = 0;
  uint32_t detectionWindowStartedAt_ = 0;
  uint32_t lastShakeAt_ = 0;
  bool hasShaken_ = false;
  uint32_t previousHighRotationAt_ = 0;
  bool hasPreviousHigh_ = false;
  uint32_t reversalWindowStartedAt_ = 0;
  uint32_t quietStartedAt_ = 0;
  bool quietStarted_ = false;
  unsigned int spikeCount_ = 0;
  unsigned int reversalCount_ = 0;
  float prevGx_ = 0, prevGy_ = 0, prevGz_ = 0, prevMag_ = 0;
  bool armed_ = true;
  bool emittedThisSample_ = false;
};

// STILL <-> MOVING; emits MOV and STP strictly alternating.
class MoveStopDetector {
 public:
  void reset();  // back to STILL without emitting
  void update(const ImuSample& s, const Derived& d, EventList& out);
  bool moving() const { return moving_; }

 private:
  bool moving_ = false;
  bool candidate_ = false;
  uint32_t activeSince_ = 0;
  uint32_t lastActiveAt_ = 0;
};

// Still-break (얼음 땡). One SBR per arm().
class StillBreakDetector {
 public:
  void arm();
  void disarm() { state_ = State::Off; }
  bool armed() const { return state_ != State::Off; }
  void update(const ImuSample& s, const Derived& d, EventList& out);

 private:
  enum class State : uint8_t { Off, WaitStill, Holding };
  State state_ = State::Off;
  bool stillStarted_ = false;
  uint32_t stillSince_ = 0;
  bool violating_ = false;
  uint32_t violationSince_ = 0;
  float baseX_ = 0, baseY_ = 0, baseZ_ = 1;
};

// Spin (팽이). One SPN per arm() (false starts under kSpinMinTurns are ignored).
class SpinDetector {
 public:
  void arm();
  void disarm() { state_ = State::Off; }
  bool armed() const { return state_ != State::Off; }
  bool saturated() const { return saturated_; }
  void update(const ImuSample& s, const Derived& d, EventList& out);

 private:
  enum class State : uint8_t { Off, Armed, Starting, Spinning };
  void startCandidate(const ImuSample& s, const Derived& d);
  void integrate(const Derived& d);
  void finish(EventList& out);
  State state_ = State::Off;
  uint32_t startedAt_ = 0;
  bool slowStarted_ = false;
  uint32_t slowSince_ = 0;
  float axisX_ = 0, axisY_ = 0, axisZ_ = 0;
  float angleDeg_ = 0;
  float maxRpm_ = 0;
  bool saturated_ = false;
};

class ImpactDetector {
 public:
  void reset();
  void update(const ImuSample& s, const Derived& d, EventList& out);

 private:
  bool inImpact_ = false;
  uint32_t impactStartedAt_ = 0;
  float peakG_ = 0;
  bool refractory_ = false;
  uint32_t lastImpactAt_ = 0;
};

class FreeFallDetector {
 public:
  void reset();
  void update(const ImuSample& s, const Derived& d, EventList& out);

 private:
  bool falling_ = false;
  uint32_t fallStartedAt_ = 0;
  bool cooling_ = false;
  uint32_t lastThrowAt_ = 0;
};

// All detectors together. Feed every IMU sample (100 Hz) in GAME mode.
class MotionEngine {
 public:
  void reset();  // clear state (keeps gyro bias); MOV/STP back to STILL
  void update(const ImuSample& s, EventList& out);
  void calibrateOnly(const ImuSample& s);  // IDLE mode: keep bias fresh, no events

  // ARM,<event>: SBR/SPN start a one-shot measurement; MOV/STP reset the
  // state machine to STILL; SHK/IMP/THR clear cooldowns.
  bool arm(proto::EventKind kind);

  const Derived& last() const { return derived_; }
  const GyroBias& bias() const { return bias_; }
  bool sbrArmed() const { return sbr_.armed(); }
  bool spnArmed() const { return spn_.armed(); }
  bool spnSaturated() const { return spn_.saturated(); }
  bool moving() const { return moveStop_.moving(); }

 private:
  void derive(const ImuSample& s);
  GyroBias bias_;
  Derived derived_;
  bool hasPrev_ = false;
  uint32_t prevT_ = 0;
  ShakeDetector shake_;
  MoveStopDetector moveStop_;
  StillBreakDetector sbr_;
  SpinDetector spn_;
  ImpactDetector imp_;
  FreeFallDetector thr_;
};

}  // namespace motion
