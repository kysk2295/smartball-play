#include "Feedback.h"

#include <Adafruit_DRV2605.h>
#include <Adafruit_NeoPixel.h>
#include <Wire.h>

#include "Config.h"

namespace {

constexpr uint8_t kPinLedData = D1;    // WS2812B DIN via 330 ohm
constexpr uint8_t kPinLedPower = D2;   // HIGH = strip powered
// XIAO onboard RGB LED, active LOW.
constexpr uint8_t kPinOnboardR = LED_RED;
constexpr uint8_t kPinOnboardG = LED_GREEN;
constexpr uint8_t kPinOnboardB = LED_BLUE;

Adafruit_NeoPixel strip(cfg::kLedCount, kPinLedData, NEO_GRB + NEO_KHZ800);
Adafruit_DRV2605 haptic;

struct Step {
  uint8_t r, g, b;
  uint16_t ms;
};

struct PatternDef {
  const Step* steps;
  uint8_t count;
  uint16_t vibMs;
};

// Patterns (spec §1-2). After the last step the LED returns to the last
// LED-command colour.
const Step kOkSteps[] = {{0, 255, 0, 150}, {0, 0, 0, 100}, {0, 255, 0, 150}, {0, 0, 0, 100}};
const Step kFailSteps[] = {{255, 0, 0, 800}};
const Step kBoomSteps[] = {{255, 0, 0, 100}, {0, 0, 0, 100}, {255, 0, 0, 100}, {0, 0, 0, 100},
                           {255, 0, 0, 100}, {0, 0, 0, 100}, {255, 0, 0, 100}, {0, 0, 0, 100},
                           {255, 0, 0, 100}, {0, 0, 0, 100}};
const Step kGoSteps[] = {{255, 255, 255, 250}};

const PatternDef kOk = {kOkSteps, 4, 80};
const PatternDef kFail = {kFailSteps, 1, 600};
const PatternDef kTick = {nullptr, 0, 40};
const PatternDef kBoom = {kBoomSteps, 10, 800};
const PatternDef kGo = {kGoSteps, 1, 0};

#if defined(SB_BALL_ID_B)
constexpr uint8_t kCaptureR = 0, kCaptureG = 255, kCaptureB = 255;   // cyan
#else
constexpr uint8_t kCaptureR = 255, kCaptureG = 0, kCaptureB = 255;   // magenta
#endif

// Keep the whole strip under kLedMaxCurrentMa (S8550 switch limit).
constexpr uint16_t kMaxChannelSum =
    static_cast<uint16_t>(static_cast<uint32_t>(cfg::kLedMaxCurrentMa) * 255u /
                          (static_cast<uint32_t>(cfg::kLedCount) * cfg::kLedMaPerChannel));

void onboardWrite(uint8_t pin, bool on) { digitalWrite(pin, on ? LOW : HIGH); }

// Bit-banged address probe on D4/D5. The core's Wire has no timeout and was
// seen to hang forever on this bus when the DRV2605L did not answer, which
// froze the whole ball before BLE started. Only call Wire if this sees an ACK.
bool driverAnswers(uint8_t address) {
  constexpr uint8_t sda = D4, scl = D5;
  auto release = [](uint8_t pin) { pinMode(pin, INPUT); };  // external pull-ups
  auto pullLow = [](uint8_t pin) {
    pinMode(pin, OUTPUT);
    digitalWrite(pin, LOW);
  };
  auto wait = [] { delayMicroseconds(10); };

  release(sda);
  release(scl);
  wait();
  if (!digitalRead(sda) || !digitalRead(scl)) return false;  // no pull-ups: nothing there

  pullLow(sda);  // START
  wait();
  pullLow(scl);
  wait();
  const uint8_t byte = address << 1;  // write
  for (int8_t bit = 7; bit >= 0; --bit) {
    if (byte & (1 << bit)) release(sda); else pullLow(sda);
    wait();
    release(scl);
    wait();
    pullLow(scl);
    wait();
  }
  release(sda);
  wait();
  release(scl);
  wait();
  const bool ack = digitalRead(sda) == LOW;
  pullLow(scl);
  wait();
  pullLow(sda);  // STOP
  wait();
  release(scl);
  wait();
  release(sda);
  wait();
  return ack;
}

}  // namespace

void Feedback::begin() {
  pinMode(kPinLedPower, OUTPUT);
  digitalWrite(kPinLedPower, LOW);
  pinMode(kPinOnboardR, OUTPUT);
  pinMode(kPinOnboardG, OUTPUT);
  pinMode(kPinOnboardB, OUTPUT);
  onboardWrite(kPinOnboardR, false);
  onboardWrite(kPinOnboardG, false);
  onboardWrite(kPinOnboardB, false);
  onboardMask_ = 0;

  strip.begin();  // data pin LOW
  strip.clear();

  // External I2C (D4 SDA / D5 SCL). The IMU uses Wire1 internally.
  hapticPresent_ = driverAnswers(DRV2605_ADDR);
  if (hapticPresent_) {
    Wire.begin();
    hapticPresent_ = haptic.begin(&Wire);
  }
  if (hapticPresent_) {
    haptic.useERM();
    haptic.setMode(DRV2605_MODE_REALTIME);
    haptic.setRealtimeValue(0);
  }
}

void Feedback::setColor(uint8_t r, uint8_t g, uint8_t b) {
  base_ = {r, g, b};
  pattern_ = nullptr;
}

void Feedback::allOff() {
  base_ = {0, 0, 0};
  pattern_ = nullptr;
  stopVibration();
}

void Feedback::stopVibration() {
  if (vibOn_ && hapticPresent_) haptic.setRealtimeValue(0);
  vibOn_ = false;
  mirrorOn_ = false;
}

void Feedback::vibrate(uint16_t ms, uint32_t now) {
  if (ms == 0) {
    stopVibration();
    return;
  }
  if (ms > cfg::kVibMaxMs) ms = cfg::kVibMaxMs;
  vibOn_ = true;
  vibStartedAt_ = now;
  vibMs_ = ms;
  if (hapticPresent_) {
    haptic.setRealtimeValue(cfg::kVibStrength);
  } else {
    mirrorOn_ = true;
    mirrorUntilMs_ = ms < cfg::kVibMirrorMaxMs ? ms : cfg::kVibMirrorMaxMs;
  }
}

void Feedback::playPattern(proto::Pattern pattern, uint32_t now) {
  const PatternDef* def = nullptr;
  switch (pattern) {
    case proto::Pattern::Ok: def = &kOk; break;
    case proto::Pattern::Fail: def = &kFail; break;
    case proto::Pattern::Tick: def = &kTick; break;
    case proto::Pattern::Boom: def = &kBoom; break;
    case proto::Pattern::Go: def = &kGo; break;
    case proto::Pattern::Capture:
      // Steady capture colour, no vibration, held until the next LED/PAT command.
      stopVibration();
      setColor(kCaptureR, kCaptureG, kCaptureB);
      return;
    default: return;
  }
  if (def->count > 0) {
    pattern_ = def;
    step_ = 0;
    stepStartedAt_ = now;
  }
  if (def->vibMs > 0) vibrate(def->vibMs, now);
}

Feedback::Rgb Feedback::desiredColor() const {
  if (dark_) return {0, 0, 0};
  if (pattern_ != nullptr) {
    const PatternDef* def = static_cast<const PatternDef*>(pattern_);
    const Step& s = def->steps[step_];
    return {s.r, s.g, s.b};
  }
  return base_;
}

void Feedback::update(uint32_t now) {
  // Advance the pattern.
  if (pattern_ != nullptr) {
    const PatternDef* def = static_cast<const PatternDef*>(pattern_);
    while (pattern_ != nullptr && now - stepStartedAt_ >= def->steps[step_].ms) {
      stepStartedAt_ += def->steps[step_].ms;
      if (++step_ >= def->count) pattern_ = nullptr;
    }
  }
  // End the vibration.
  if (vibOn_ && now - vibStartedAt_ >= vibMs_) stopVibration();
  if (mirrorOn_ && now - vibStartedAt_ >= mirrorUntilMs_) mirrorOn_ = false;

  const Rgb c = desiredColor();
  applyStrip(c, now);
  applyOnboard(c, now);
}

void Feedback::applyStrip(const Rgb& c, uint32_t now) {
  if (shownValid_ && c == shown_) return;

  if (c.off()) {
    strip.clear();
    if (powered_) strip.show();
    digitalWrite(kPinLedPower, LOW);
    powered_ = false;
    shown_ = c;
    shownValid_ = true;
    return;
  }
  if (!powered_) {
    digitalWrite(kPinLedPower, HIGH);
    powered_ = true;
    poweredAt_ = now;
    return;  // let the strip supply settle; show on a later loop
  }
  if (now - poweredAt_ < cfg::kLedPowerSettleMs) return;

  uint16_t r = c.r, g = c.g, b = c.b;
  const uint16_t sum = r + g + b;
  if (sum > kMaxChannelSum) {
    r = static_cast<uint16_t>(static_cast<uint32_t>(r) * kMaxChannelSum / sum);
    g = static_cast<uint16_t>(static_cast<uint32_t>(g) * kMaxChannelSum / sum);
    b = static_cast<uint16_t>(static_cast<uint32_t>(b) * kMaxChannelSum / sum);
  }
  strip.fill(Adafruit_NeoPixel::Color(r, g, b));
  strip.show();
  shown_ = c;
  shownValid_ = true;
}

void Feedback::applyOnboard(const Rgb& c, uint32_t now) {
  (void)now;
  uint8_t mask;
  if (mirrorOn_) {
    mask = 7;  // white blink = "vibration" on a bare board
  } else {
    mask = (c.r >= cfg::kOnboardMirrorMin ? 1 : 0) | (c.g >= cfg::kOnboardMirrorMin ? 2 : 0) |
           (c.b >= cfg::kOnboardMirrorMin ? 4 : 0);
  }
  if (mask == onboardMask_) return;
  onboardWrite(kPinOnboardR, mask & 1);
  onboardWrite(kPinOnboardG, mask & 2);
  onboardWrite(kPinOnboardB, mask & 4);
  onboardMask_ = mask;
}
