// Ball speaker: MAX98357A on I2S (BCLK D8, LRC D9, DIN D10) with its SD pin on D3.
#pragma once

#include <Arduino.h>

class Sound {
 public:
  void begin();                 // amp off
  void update(uint32_t now);    // call every loop: turns the amp on and off
  void beep(uint16_t hz, uint16_t ms);
  void packet(const uint8_t* data, uint16_t len);  // audio characteristic (BLE callback)
  void stop();                  // silence now; call from loop() only

 private:
  void on();
  void off();
  bool on_ = false;
  bool quiet_ = false;
  uint32_t quietSince_ = 0;
  uint32_t lastReceived_ = 0;
  uint32_t lastPacketAt_ = 0;
};
