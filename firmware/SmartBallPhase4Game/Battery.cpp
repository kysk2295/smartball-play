#include "Battery.h"

#include "Config.h"

namespace {
struct Point {
  int mv, percent;
};
// Typical single LiPo cell, light load.
const Point kCurve[] = {{3300, 0},  {3500, 5},  {3600, 10}, {3680, 20}, {3740, 30}, {3770, 40},
                        {3800, 50}, {3850, 60}, {3920, 70}, {4000, 80}, {4080, 90}, {4180, 100}};
constexpr int kPoints = sizeof(kCurve) / sizeof(kCurve[0]);
}  // namespace

bool Battery::valid() const { return mv_ >= cfg::kBatteryPresentMv; }

void Battery::add(int millivolts) {
  if (mv_ == 0) {
    mv_ = static_cast<float>(millivolts);
  } else {
    mv_ += (millivolts - mv_) * cfg::kBatterySmoothing;
  }
  if (!valid()) {
    low_ = false;  // no battery (USB only) or a bad reading: do not lock the outputs
  } else if (mv_ < cfg::kBatteryLowMv) {
    low_ = true;
  } else if (mv_ > cfg::kBatteryOkMv) {
    low_ = false;
  }
}

int Battery::percent() const {
  if (!valid()) return -1;
  int p = 100;
  if (mv_ <= kCurve[0].mv) {
    p = 0;
  } else {
    for (int i = 1; i < kPoints; ++i) {
      if (mv_ < kCurve[i].mv) {
        const Point &a = kCurve[i - 1], &b = kCurve[i];
        p = a.percent + static_cast<int>((mv_ - a.mv) * (b.percent - a.percent) / (b.mv - a.mv));
        break;
      }
    }
  }
  // The app reads "5 or less" as "light and speaker are off".
  if (low_) return p > cfg::kBatteryLowPercent ? cfg::kBatteryLowPercent : p;
  return p > cfg::kBatteryLowPercent ? p : cfg::kBatteryLowPercent + 1;
}

bool PowerInput::update(bool has5V, bool charging, uint32_t now) {
  const Power p = !has5V ? Power::None : charging ? Power::Charging : Power::Idle;
  if (p != seen_) {
    seen_ = p;
    seenAt_ = now;
  }
  if (p == state_ || now - seenAt_ < cfg::kPowerStableMs) return false;
  state_ = p;
  return true;
}
