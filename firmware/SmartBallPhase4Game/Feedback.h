// LED strip (WS2812B on D1, power switch D2), DRV2605L haptic (I2C on D4/D5),
// onboard RGB mirror, and the non-blocking pattern player.
#pragma once

#include <Arduino.h>

#include "Protocol.h"

class Feedback {
 public:
  void begin();
  void update(uint32_t now);  // call every loop; never blocks

  void setColor(uint8_t r, uint8_t g, uint8_t b);  // LED command; cancels a pattern
  void vibrate(uint16_t ms, uint32_t now);         // 0 = stop
  void playPattern(proto::Pattern pattern, uint32_t now);
  void allOff();                                   // IDLE mode

  // Low battery: light off whatever the commands say; vibration still works.
  void setDark(bool dark) { dark_ = dark; }

  bool hapticPresent() const { return hapticPresent_; }
  bool vibrating() const { return vibOn_; }

 private:
  struct Rgb {
    uint8_t r, g, b;
    bool operator==(const Rgb& o) const { return r == o.r && g == o.g && b == o.b; }
    bool operator!=(const Rgb& o) const { return !(*this == o); }
    bool off() const { return r == 0 && g == 0 && b == 0; }
  };

  Rgb desiredColor() const;
  void applyStrip(const Rgb& c, uint32_t now);
  void applyOnboard(const Rgb& c, uint32_t now);
  void stopVibration();

  Rgb base_ = {0, 0, 0};
  bool dark_ = false;
  // Pattern player
  const void* pattern_ = nullptr;  // const PatternDef*
  uint8_t step_ = 0;
  uint32_t stepStartedAt_ = 0;
  // Vibration
  bool hapticPresent_ = false;
  bool vibOn_ = false;
  uint32_t vibStartedAt_ = 0;
  uint16_t vibMs_ = 0;
  uint32_t mirrorUntilMs_ = 0;   // bare board: onboard white blink for "vibration"
  bool mirrorOn_ = false;
  // Strip state
  bool powered_ = false;
  uint32_t poweredAt_ = 0;
  bool shownValid_ = false;
  Rgb shown_ = {0, 0, 0};
  // Onboard state (bitmask r=1 g=2 b=4, 0xFF = unknown)
  uint8_t onboardMask_ = 0xFF;
};
