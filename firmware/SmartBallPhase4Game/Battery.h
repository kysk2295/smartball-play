// Battery level from smoothed voltage, and the low-battery state in which the ball
// keeps its light and speaker off, and whether charging power arrives. Pure C++, also built in the host tests.
#pragma once

#include <stdint.h>

// Fifth field of the S message.
enum class Power : uint8_t {
  None = 0,      // no 5 V on the XIAO 5V pin
  Charging = 1,  // 5 V present, charger running
  Idle = 2,      // 5 V present, charger not running: full, or it stopped
};

// Debounced: a wireless receiver can come and go while the ball is being placed.
class PowerInput {
 public:
  // Returns true when the reported state changed.
  bool update(bool has5V, bool charging, uint32_t now);
  Power state() const { return state_; }

 private:
  Power state_ = Power::None;
  Power seen_ = Power::None;
  uint32_t seenAt_ = 0;
};

class Battery {
 public:
  void add(int millivolts);  // one reading every cfg::kBatterySampleMs
  int percent() const;       // 0..100, -1 = unknown. Never above kBatteryLowPercent while low().
  bool low() const { return low_; }
  int millivolts() const { return static_cast<int>(mv_); }

 private:
  bool valid() const;
  float mv_ = 0;
  bool low_ = false;
};
