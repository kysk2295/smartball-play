#include "Motion.h"

#include <math.h>

#include "Config.h"

using proto::EventKind;

namespace motion {
namespace {

inline float mag3(float x, float y, float z) { return sqrtf(x * x + y * y + z * z); }
inline uint32_t roundU(float v) { return v <= 0.0f ? 0u : static_cast<uint32_t>(v + 0.5f); }

}  // namespace

// ---------------------------------------------------------------------------
// GyroBias
// ---------------------------------------------------------------------------
void GyroBias::resetWindow() {
  n_ = 0;
  for (int i = 0; i < 3; ++i) {
    sum_[i] = 0;
    gMin_[i] = aMin_[i] = 1e9f;
    gMax_[i] = aMax_[i] = -1e9f;
  }
}

void GyroBias::add(const ImuSample& s) {
  if (n_ == 0) resetWindow();
  const float g[3] = {s.gx, s.gy, s.gz};
  const float a[3] = {s.ax, s.ay, s.az};
  for (int i = 0; i < 3; ++i) {
    sum_[i] += g[i];
    if (g[i] < gMin_[i]) gMin_[i] = g[i];
    if (g[i] > gMax_[i]) gMax_[i] = g[i];
    if (a[i] < aMin_[i]) aMin_[i] = a[i];
    if (a[i] > aMax_[i]) aMax_[i] = a[i];
    // Early abort: this window can no longer qualify.
    if (gMax_[i] - gMin_[i] > cfg::kBiasMaxGyroRangeDps ||
        aMax_[i] - aMin_[i] > cfg::kBiasMaxAccelRangeG) {
      n_ = 0;
      return;
    }
  }
  if (++n_ < cfg::kBiasWindowSamples) return;

  const float mx = sum_[0] / n_, my = sum_[1] / n_, mz = sum_[2] / n_;
  if (fabsf(mx) <= cfg::kBiasMaxAbsDps && fabsf(my) <= cfg::kBiasMaxAbsDps &&
      fabsf(mz) <= cfg::kBiasMaxAbsDps) {
    bx = mx;
    by = my;
    bz = mz;
    calibrated_ = true;
  }
  n_ = 0;
}

// ---------------------------------------------------------------------------
// ShakeDetector — SHAKE v0.6 (SmartBallPhase3BLE), same logic and constants.
// ---------------------------------------------------------------------------
void ShakeDetector::reset() { *this = ShakeDetector(); }

void ShakeDetector::clearWindows() {
  quietStarted_ = false;
  spikeCount_ = 0;
  reversalCount_ = 0;
  hasPreviousHigh_ = false;
}

void ShakeDetector::emit(uint32_t now, float intensity, EventList& out) {
  const float normalized = intensity < 1.0f ? intensity : 1.0f;
  out.push(EventKind::Shk, roundU(normalized * 100.0f));
  lastShakeAt_ = now;
  hasShaken_ = true;
  armed_ = false;
  emittedThisSample_ = true;
  clearWindows();
}

void ShakeDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  // The v0.6 thresholds were tuned with a ~50 ms loop; keep that rate.
  if (fed_ && s.tMs - lastFedAt_ < cfg::kShakeSamplePeriodMs) return;
  fed_ = true;
  lastFedAt_ = s.tMs;
  emittedThisSample_ = false;

  const uint32_t now = s.tMs;
  const float accelDelta = d.accelDelta;
  const float gyroMagnitude = d.rawGyroMagnitude;

  if (!armed_) {
    const bool isQuiet = accelDelta <= cfg::kRearmAccelDeltaThresholdG &&
                         gyroMagnitude <= cfg::kRearmGyroThresholdDps;
    const bool lockExpired = now - lastShakeAt_ >= cfg::kMaxLockMs;
    if (lockExpired) {
      armed_ = true;
      clearWindows();
    } else if (isQuiet) {
      if (!quietStarted_) {
        quietStarted_ = true;
        quietStartedAt_ = now;
      } else if (now - quietStartedAt_ >= cfg::kRearmQuietMs) {
        armed_ = true;
        clearWindows();
      }
    } else {
      quietStarted_ = false;
    }
  }

  const bool cooldownFinished = !hasShaken_ || now - lastShakeAt_ >= cfg::kCooldownMs;
  const bool detectionAllowed = armed_ && cooldownFinished;
  const bool isSpike = accelDelta >= cfg::kAccelDeltaThresholdG &&
                       gyroMagnitude >= cfg::kGyroMagnitudeThresholdDps;

  if (detectionAllowed && isSpike) {
    if (spikeCount_ == 0 || now - detectionWindowStartedAt_ > cfg::kDetectionWindowMs) {
      detectionWindowStartedAt_ = now;
      spikeCount_ = 1;
    } else {
      spikeCount_ += 1;
    }
    if (spikeCount_ >= cfg::kRequiredSpikes) {
      const float accelIntensity = accelDelta / 1.5f;
      const float gyroIntensity = gyroMagnitude / 400.0f;
      emit(now, accelIntensity > gyroIntensity ? accelIntensity : gyroIntensity, out);
    }
  } else if (spikeCount_ > 0 && now - detectionWindowStartedAt_ > cfg::kDetectionWindowMs) {
    spikeCount_ = 0;
  }

  // Direction-reversal path (wrist shake with little linear acceleration).
  if (detectionAllowed && gyroMagnitude >= cfg::kReversalGyroThresholdDps) {
    if (hasPreviousHigh_ && now - previousHighRotationAt_ <= cfg::kDetectionWindowMs) {
      const float dot = s.gx * prevGx_ + s.gy * prevGy_ + s.gz * prevGz_;
      const float denominator = gyroMagnitude * prevMag_;
      const float cosine = denominator > 0.0f ? dot / denominator : 1.0f;
      if (cosine <= cfg::kReversalCosineThreshold) {
        if (reversalCount_ == 0 ||
            now - reversalWindowStartedAt_ > cfg::kDetectionWindowMs) {
          reversalWindowStartedAt_ = now;
          reversalCount_ = 1;
        } else {
          reversalCount_ += 1;
        }
        if (reversalCount_ >= 2) emit(now, gyroMagnitude / 400.0f, out);
      }
    }
    if (!emittedThisSample_) {
      hasPreviousHigh_ = true;
      previousHighRotationAt_ = now;
      prevGx_ = s.gx;
      prevGy_ = s.gy;
      prevGz_ = s.gz;
      prevMag_ = gyroMagnitude;
    }
  } else if (hasPreviousHigh_ && now - previousHighRotationAt_ > cfg::kDetectionWindowMs) {
    hasPreviousHigh_ = false;
    reversalCount_ = 0;
  }
}

// ---------------------------------------------------------------------------
// MoveStopDetector
// ---------------------------------------------------------------------------
void MoveStopDetector::reset() { *this = MoveStopDetector(); }

void MoveStopDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  const uint32_t now = s.tMs;
  const bool active = d.accelDelta >= cfg::kMoveAccelDeltaG || d.gyroMagnitude >= cfg::kMoveGyroDps;

  if (!moving_) {
    if (active) {
      if (!candidate_ || now - lastActiveAt_ > cfg::kMoveGapMs) {
        candidate_ = true;
        activeSince_ = now;
      }
      lastActiveAt_ = now;
      if (now - activeSince_ >= cfg::kMoveConfirmMs) {
        moving_ = true;
        candidate_ = false;
        out.push(EventKind::Mov);
      }
    } else if (candidate_ && now - lastActiveAt_ > cfg::kMoveGapMs) {
      candidate_ = false;
    }
    return;
  }

  if (active) {
    lastActiveAt_ = now;
  } else if (now - lastActiveAt_ >= cfg::kStopQuietMs) {
    moving_ = false;
    out.push(EventKind::Stp, now - lastActiveAt_);
  }
}

// ---------------------------------------------------------------------------
// StillBreakDetector
// ---------------------------------------------------------------------------
void StillBreakDetector::arm() {
  state_ = State::WaitStill;
  stillStarted_ = false;
  violating_ = false;
}

void StillBreakDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  if (state_ == State::Off) return;
  const uint32_t now = s.tMs;

  if (state_ == State::WaitStill) {
    // Before holding counts, use |a| change + gyro (orientation may still settle).
    const bool still = d.accelDelta <= cfg::kSbrStillAccelG + 0.05f &&
                       d.gyroMagnitude <= cfg::kSbrStillGyroDps;
    if (!still) {
      stillStarted_ = false;
      return;
    }
    if (!stillStarted_) {
      stillStarted_ = true;
      stillSince_ = now;
      baseX_ = s.ax;
      baseY_ = s.ay;
      baseZ_ = s.az;
      return;
    }
    // Track the current orientation while settling.
    baseX_ += (s.ax - baseX_) * 0.2f;
    baseY_ += (s.ay - baseY_) * 0.2f;
    baseZ_ += (s.az - baseZ_) * 0.2f;
    if (now - stillSince_ >= cfg::kSbrSettleMs) {
      state_ = State::Holding;
      violating_ = false;
    }
    return;
  }

  // Holding: compare against a slowly moving baseline vector.
  const float change = mag3(s.ax - baseX_, s.ay - baseY_, s.az - baseZ_);
  const float gyro = d.gyroMagnitude;
  const bool violation = change > cfg::kSbrStillAccelG || gyro > cfg::kSbrStillGyroDps;
  if (!violation) {
    violating_ = false;
    baseX_ += (s.ax - baseX_) * cfg::kSbrBaselineAlpha;
    baseY_ += (s.ay - baseY_) * cfg::kSbrBaselineAlpha;
    baseZ_ += (s.az - baseZ_) * cfg::kSbrBaselineAlpha;
    return;
  }
  if (!violating_) {
    violating_ = true;
    violationSince_ = now;
  }
  const bool hard = change > cfg::kSbrStillAccelG * cfg::kSbrHardBreakFactor ||
                    gyro > cfg::kSbrStillGyroDps * cfg::kSbrHardBreakFactor;
  if (hard || now - violationSince_ >= cfg::kSbrBreakConfirmMs) {
    out.push(EventKind::Sbr, violationSince_ - stillSince_);
    state_ = State::Off;
  }
}

// ---------------------------------------------------------------------------
// SpinDetector
// ---------------------------------------------------------------------------
void SpinDetector::arm() {
  state_ = State::Armed;
  saturated_ = false;
}

void SpinDetector::startCandidate(const ImuSample& s, const Derived& d) {
  state_ = State::Starting;
  startedAt_ = s.tMs;
  axisX_ = d.gx;
  axisY_ = d.gy;
  axisZ_ = d.gz;
  angleDeg_ = 0;
  maxRpm_ = 0;
  saturated_ = false;
  slowStarted_ = false;
}

void SpinDetector::integrate(const Derived& d) {
  // Spin axis = EMA of the gyro vector; rate = projection onto that axis.
  axisX_ += (d.gx - axisX_) * cfg::kSpinAxisAlpha;
  axisY_ += (d.gy - axisY_) * cfg::kSpinAxisAlpha;
  axisZ_ += (d.gz - axisZ_) * cfg::kSpinAxisAlpha;
  const float axisMag = mag3(axisX_, axisY_, axisZ_);
  float rate = d.gyroMagnitude;
  if (axisMag > 1e-3f) {
    rate = fabsf((d.gx * axisX_ + d.gy * axisY_ + d.gz * axisZ_) / axisMag);
  }
  angleDeg_ += rate * (static_cast<float>(d.dtMs) / 1000.0f);
  const float rpm = rate / 6.0f;
  if (rpm > maxRpm_) maxRpm_ = rpm;
  if (fabsf(d.gx) >= cfg::kGyroSaturationDps || fabsf(d.gy) >= cfg::kGyroSaturationDps ||
      fabsf(d.gz) >= cfg::kGyroSaturationDps) {
    saturated_ = true;
  }
}

void SpinDetector::finish(EventList& out) {
  const uint32_t turns = static_cast<uint32_t>(angleDeg_ / 360.0f);
  if (turns < cfg::kSpinMinTurns) {
    state_ = State::Armed;  // false start: keep waiting for a real spin
    return;
  }
  out.push(EventKind::Spn, roundU(maxRpm_), turns);
  state_ = State::Off;
}

void SpinDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  const uint32_t now = s.tMs;
  switch (state_) {
    case State::Off:
      return;
    case State::Armed:
      if (d.gyroMagnitude >= cfg::kSpinStartDps) {
        startCandidate(s, d);
        integrate(d);
      }
      return;
    case State::Starting:
      if (d.gyroMagnitude < cfg::kSpinStartDps) {
        state_ = State::Armed;
        return;
      }
      integrate(d);
      if (now - startedAt_ >= cfg::kSpinStartConfirmMs) state_ = State::Spinning;
      return;
    case State::Spinning:
      integrate(d);
      if (d.gyroMagnitude < cfg::kSpinStopDps) {
        if (!slowStarted_) {
          slowStarted_ = true;
          slowSince_ = now;
        } else if (now - slowSince_ >= cfg::kSpinStopQuietMs) {
          finish(out);
          return;
        }
      } else {
        slowStarted_ = false;
      }
      if (now - startedAt_ >= cfg::kSpinMaxMs) finish(out);
      return;
  }
}

// ---------------------------------------------------------------------------
// ImpactDetector
// ---------------------------------------------------------------------------
void ImpactDetector::reset() { *this = ImpactDetector(); }

void ImpactDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  const uint32_t now = s.tMs;
  const float g = d.accelMagnitude;
  if (refractory_) {
    if (now - lastImpactAt_ < cfg::kImpactRefractoryMs) return;
    refractory_ = false;
  }
  if (!inImpact_) {
    if (g >= cfg::kImpactThresholdG) {
      inImpact_ = true;
      impactStartedAt_ = now;
      peakG_ = g;
    }
    return;
  }
  if (g > peakG_) peakG_ = g;
  if (g < cfg::kImpactThresholdG || now - impactStartedAt_ >= cfg::kImpactWindowMs) {
    out.push(EventKind::Imp, roundU(peakG_ * 10.0f));
    inImpact_ = false;
    refractory_ = true;
    lastImpactAt_ = now;
  }
}

// ---------------------------------------------------------------------------
// FreeFallDetector
// ---------------------------------------------------------------------------
void FreeFallDetector::reset() { *this = FreeFallDetector(); }

void FreeFallDetector::update(const ImuSample& s, const Derived& d, EventList& out) {
  const uint32_t now = s.tMs;
  const float g = d.accelMagnitude;
  if (cooling_) {
    if (now - lastThrowAt_ < cfg::kFreeFallCooldownMs) return;
    cooling_ = false;
  }
  if (!falling_) {
    if (g < cfg::kFreeFallEnterG) {
      falling_ = true;
      fallStartedAt_ = now;
    }
    return;
  }
  if (g >= cfg::kFreeFallExitG) {
    falling_ = false;
    const uint32_t duration = now - fallStartedAt_;
    if (duration >= cfg::kFreeFallMinMs) {
      out.push(EventKind::Thr, duration);
      cooling_ = true;
      lastThrowAt_ = now;
    }
  }
}

// ---------------------------------------------------------------------------
// MotionEngine
// ---------------------------------------------------------------------------
void MotionEngine::reset() {
  shake_.reset();
  moveStop_.reset();
  sbr_.disarm();
  spn_.disarm();
  imp_.reset();
  thr_.reset();
  hasPrev_ = false;
}

void MotionEngine::derive(const ImuSample& s) {
  Derived& d = derived_;
  d.accelMagnitude = mag3(s.ax, s.ay, s.az);
  d.accelDelta = fabsf(d.accelMagnitude - 1.0f);
  d.rawGyroMagnitude = mag3(s.gx, s.gy, s.gz);
  d.gx = s.gx - bias_.bx;
  d.gy = s.gy - bias_.by;
  d.gz = s.gz - bias_.bz;
  d.gyroMagnitude = mag3(d.gx, d.gy, d.gz);
  uint32_t dt = hasPrev_ ? s.tMs - prevT_ : cfg::kSamplePeriodMs;
  if (dt > cfg::kMaxSampleDtMs) dt = cfg::kMaxSampleDtMs;
  d.dtMs = dt;
  hasPrev_ = true;
  prevT_ = s.tMs;
}

void MotionEngine::calibrateOnly(const ImuSample& s) {
  bias_.add(s);
  hasPrev_ = false;
}

void MotionEngine::update(const ImuSample& s, EventList& out) {
  bias_.add(s);
  derive(s);
  shake_.update(s, derived_, out);
  moveStop_.update(s, derived_, out);
  sbr_.update(s, derived_, out);
  spn_.update(s, derived_, out);
  imp_.update(s, derived_, out);
  thr_.update(s, derived_, out);
}

bool MotionEngine::arm(EventKind kind) {
  switch (kind) {
    case EventKind::Sbr: sbr_.arm(); return true;
    case EventKind::Spn: spn_.arm(); return true;
    case EventKind::Mov:
    case EventKind::Stp: moveStop_.reset(); return true;
    case EventKind::Shk: shake_.reset(); return true;
    case EventKind::Imp: imp_.reset(); return true;
    case EventKind::Thr: thr_.reset(); return true;
    default: return false;
  }
}

}  // namespace motion
